import AVFoundation

/// Plays files, streams and downloaded episodes, also with the screen locked.
@MainActor
final class AudioEngine: NSObject, PlaybackEngine {
    var onEvent: ((EngineEvent) -> Void)?
    let maxSpeed = 3.0

    private let player = AVPlayer()
    private var speed = 1.0
    private var wantsPlay = false
    /// Where to start once the item is ready. Until then time reports mean nothing.
    private var pendingStart: Double?
    private var seekCount = 0
    private var controlWatch: NSKeyValueObservation?
    private var statusWatch: NSKeyValueObservation?
    private var mixTask: Task<Void, Never>?
    private var timeWatch: Any?

    override init() {
        super.init()
        player.allowsExternalPlayback = false
        // Local video files keep sounding when the screen locks.
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        timeWatch = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.report(time) }
        }
        controlWatch = player.observe(\.timeControlStatus) { [weak self] _, _ in
            Task { @MainActor in self?.reportControl() }
        }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(didEnd), name: AVPlayerItem.didPlayToEndTimeNotification, object: nil)
        center.addObserver(self, selector: #selector(didFail), name: AVPlayerItem.failedToPlayToEndTimeNotification, object: nil)
    }

    func load(_ request: EngineRequest) {
        guard let url = request.url else { onEvent?(.failed("لا يوجد ملف صوت لهذا المقطع.")); return }
        speed = request.speed
        wantsPlay = request.autoplay
        pendingStart = request.start
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: url.isFileURL])
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = request.isMusic ? .spectral : .timeDomain
        statusWatch = item.observe(\.status) { [weak self, weak item] _, _ in
            Task { @MainActor in
                guard let self, let item, item === self.player.currentItem else { return }
                self.statusChanged(item)
            }
        }
        player.volume = 1
        player.replaceCurrentItem(with: item)
        onEvent?(.buffering(true))
        mixTask?.cancel()
        mixTask = Task {
            guard let track = try? await asset.loadTracks(withMediaType: .audio).first, !Task.isCancelled else { return }
            item.audioMix = VoiceBoost.mix(for: track)
        }
    }

    private func statusChanged(_ item: AVPlayerItem) {
        switch item.status {
        case .readyToPlay:
            let length = item.duration.seconds
            if length.isFinite, length > 0 { onEvent?(.duration(length)) }
            guard let start = pendingStart else { return }
            guard start > 0 else { begin(); return }
            item.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor in
                    guard let self, item === self.player.currentItem else { return }
                    self.begin()
                }
            }
        case .failed:
            onEvent?(.buffering(false))
            onEvent?(.failed(Self.explain(item.error)))
        default: break
        }
    }

    private func begin() {
        pendingStart = nil
        if wantsPlay { play() } else { onEvent?(.buffering(false)) }
    }

    func play() {
        wantsPlay = true
        guard pendingStart == nil else { return }
        player.defaultRate = Float(speed)
        player.play()
    }

    func pause() {
        wantsPlay = false
        player.pause()
    }

    func seek(to time: Double) {
        if pendingStart != nil { pendingStart = time; return }
        seekCount += 1
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.seekCount -= 1 }
        }
    }

    func setSpeed(_ speed: Double) {
        self.speed = speed
        player.defaultRate = Float(speed)
        if player.timeControlStatus != .paused { player.rate = Float(speed) }
    }

    func setVolume(_ volume: Float) { player.volume = volume }

    func unload() {
        wantsPlay = false
        pendingStart = nil
        mixTask?.cancel()
        statusWatch = nil
        player.replaceCurrentItem(with: nil)
    }

    private func report(_ time: CMTime) {
        guard pendingStart == nil, seekCount == 0, time.isNumeric, player.currentItem != nil else { return }
        onEvent?(.time(time.seconds))
    }

    private func reportControl() {
        guard player.currentItem != nil, pendingStart == nil else { return }
        switch player.timeControlStatus {
        case .playing: onEvent?(.buffering(false)); onEvent?(.playing(true))
        case .waitingToPlayAtSpecifiedRate: onEvent?(.buffering(true))
        case .paused: onEvent?(.buffering(false)); onEvent?(.playing(false))
        @unknown default: break
        }
    }

    @objc private nonisolated func didEnd(_ note: Notification) {
        let item = note.object as? AVPlayerItem
        Task { @MainActor in
            guard item === player.currentItem else { return }
            wantsPlay = false
            onEvent?(.ended)
        }
    }

    @objc private nonisolated func didFail(_ note: Notification) {
        let item = note.object as? AVPlayerItem
        let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
        Task { @MainActor in
            guard item === player.currentItem else { return }
            onEvent?(.failed(Self.explain(error)))
        }
    }

    private static func explain(_ error: Error?) -> String {
        guard let error = error as NSError? else { return "تعذّر تشغيل هذا المقطع." }
        if error.domain == NSURLErrorDomain { return "تعذّر الاتصال. تحقّق من الإنترنت ثم حاول مجددًا." }
        if error.domain == AVFoundationErrorDomain,
           [AVError.fileFormatNotRecognized.rawValue, AVError.decoderNotFound.rawValue].contains(error.code) {
            return "صيغة هذا الملف غير مدعومة على iPhone."
        }
        return "تعذّر تشغيل هذا المقطع: \(error.localizedDescription)"
    }
}
