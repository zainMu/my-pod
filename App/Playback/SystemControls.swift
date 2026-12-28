import AVFoundation
import MediaPlayer
import UIKit

/// The audio session, the lock screen, Control Center and headphone buttons.
@MainActor
final class SystemControls {
    private let player: Player
    private var coverFor: String?
    private var cover: MPMediaItemArtwork?
    private var resumesAfterInterruption = false

    init(player: Player) {
        self.player = player
        addCommands()
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let kind = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            MainActor.assumeIsolated { self?.interrupted(kind, options) }
        }
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            MainActor.assumeIsolated { self?.player.pause() }
        }
    }

    func prepareSession(for item: MediaItem) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: item.mode == .podcast && !item.isYouTube ? .spokenAudio : .default)
        try? session.setActive(true)
        // YouTube only plays while its video is on screen, so the phone must not lock by itself.
        UIApplication.shared.isIdleTimerDisabled = item.isYouTube
    }

    private func interrupted(_ kind: UInt?, _ options: UInt) {
        if kind == AVAudioSession.InterruptionType.began.rawValue {
            resumesAfterInterruption = player.isPlaying
            player.pause()
        } else if resumesAfterInterruption {
            resumesAfterInterruption = false
            if AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume) { player.resume() }
        }
    }

    private func addCommands() {
        let player = player
        let center = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor (Player) -> Void) {
            command.addTarget { [weak player] _ in
                guard let player else { return .commandFailed }
                return MainActor.assumeIsolated {
                    guard player.currentID != nil else { return .noActionableNowPlayingItem }
                    action(player)
                    return .success
                }
            }
        }
        on(center.playCommand) { $0.resume() }
        on(center.pauseCommand) { $0.pause() }
        on(center.togglePlayPauseCommand) { $0.toggle() }
        on(center.skipBackwardCommand) { $0.skipBack() }
        on(center.skipForwardCommand) { $0.skipForward() }
        on(center.nextTrackCommand) { $0.next() }
        on(center.previousTrackCommand) { $0.previous() }
        center.changePlaybackPositionCommand.addTarget { [weak player] event in
            guard let player, let time = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            MainActor.assumeIsolated { player.seek(to: time) }
            return .success
        }
    }

    func update() {
        let info = MPNowPlayingInfoCenter.default()
        if !player.isPlaying { UIApplication.shared.isIdleTimerDisabled = false }
        // While a video plays, its own player fills in the lock screen.
        guard let item = player.item, !item.isYouTube else {
            info.nowPlayingInfo = nil
            return
        }
        let center = MPRemoteCommandCenter.shared()
        let isMusic = item.mode == .music
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: player.settings.skipBack)]
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: player.settings.skipForward)]
        center.skipBackwardCommand.isEnabled = !isMusic
        center.skipForwardCommand.isEnabled = !isMusic
        center.nextTrackCommand.isEnabled = isMusic
        center.previousTrackCommand.isEnabled = isMusic

        var now: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPMediaItemPropertyArtist: item.author,
            MPMediaItemPropertyAlbumTitle: item.collection,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.position,
            MPNowPlayingInfoPropertyPlaybackRate: player.isPlaying ? player.speed : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: player.speed,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if player.duration > 0 { now[MPMediaItemPropertyPlaybackDuration] = player.duration }
        if coverFor == item.id, let cover { now[MPMediaItemPropertyArtwork] = cover }
        info.nowPlayingInfo = now
        if coverFor != item.id { loadCover(of: item) }
    }

    private func loadCover(of item: MediaItem) {
        coverFor = item.id
        cover = nil
        Task {
            let image = await ArtworkStore.shared.image(for: item)
            guard coverFor == item.id else { return }
            cover = Self.wrap(image)
            update()
        }
    }

    /// The system asks for the picture on its own thread.
    private nonisolated static func wrap(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
