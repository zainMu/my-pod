import Foundation
import Observation
import SwiftUI

/// The one place that decides what plays. Views, the player of iOS and the sleep timer all go through it.
@MainActor @Observable
final class Player {
    enum RepeatMode: String, CaseIterable { case off, all, one }

    private(set) var currentID: String?
    private(set) var isPlaying = false
    private(set) var isBuffering = false
    private(set) var position: Double = 0
    private(set) var duration: Double = 0
    private(set) var speed: Double = 1
    private(set) var upNext: [String] = []
    private(set) var isShuffled = false
    var repeatMode = RepeatMode.off
    var problem: String?

    let sleep = SleepTimer()

    @ObservationIgnored let library: Library
    @ObservationIgnored let settings: AppSettings
    /// Called when the player of iOS needs to hear about a change, and every minute while playing,
    /// so that its clock does not drift.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var lastAnnouncement = Date.distantPast
    @ObservationIgnored var willPlay: ((MediaItem) -> Void)?

    @ObservationIgnored private let engine: PlaybackEngine
    /// Whether the engine holds the current item. After a launch, a failure or the end of the queue it does not.
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var history: [String] = []
    /// The whole list the current item was started from, for "repeat all" and undoing shuffle.
    @ObservationIgnored private var wholeList: [String] = []
    @ObservationIgnored private var pausedAt: Date?
    @ObservationIgnored private var lastSave = Date.distantPast
    @ObservationIgnored private var ignoreTimeUntil = Date.distantPast
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var lastTick = Date.now
    @ObservationIgnored private let shake = ShakeDetector()

    var item: MediaItem? { currentID.flatMap { library.items[$0] } }
    var chapter: Chapter? { item?.chapter(at: position) }
    var maxSpeed: Double { engine.maxSpeed }

    init(library: Library, settings: AppSettings, engine: PlaybackEngine) {
        self.library = library
        self.settings = settings
        self.engine = engine
        engine.onEvent = { [weak self] in self?.handle($0) }
        shake.onShake = { [weak self] in self?.extendSleep() }
        // Show the last item where it stopped. It loads when the user presses play.
        if let id = library.currentID, let item = library.items[id] {
            currentID = id
            position = item.resumePosition
            duration = item.duration
            speed = speed(for: item)
            upNext = library.upNext.filter { library.items[$0] != nil }
        }
    }

    // MARK: Starting

    /// Plays an item, with the items after it in `list` lined up to follow. A playlist always goes on
    /// to the next one; for a folder of lectures the user can turn that off.
    func play(_ item: MediaItem, in list: [MediaItem] = [], isPlaylist: Bool = false, from start: Double? = nil) {
        if item.id == currentID, isLoaded {
            if !list.isEmpty { lineUp(list, after: item, isPlaylist: isPlaylist); saveQueue() }
            if let start { seek(to: start) }
            resume()
            return
        }
        rememberCurrent()
        lineUp(list, after: item, isPlaylist: isPlaylist)
        begin(item, from: start)
    }

    private func lineUp(_ list: [MediaItem], after item: MediaItem, isPlaylist: Bool) {
        list.forEach { if library.items[$0.id] == nil { library.put($0) } }
        wholeList = list.map(\.id)
        guard let index = wholeList.firstIndex(of: item.id), item.mode == .music || settings.playsNext || isPlaylist else { return }
        // The shuffle and repeat buttons only show with music, so they leave everything else alone.
        upNext = isShuffled && item.mode == .music ? wholeList.filter { $0 != item.id }.shuffled() : Array(wholeList[(index + 1)...])
    }

    private func begin(_ item: MediaItem, from start: Double? = nil, autoplay: Bool = true) {
        var item = item
        item.isFinished = false
        item.lastPlayedAt = .now
        let position = start ?? item.resumePosition
        item.position = position
        library.put(item)

        currentID = item.id
        self.position = position
        duration = item.duration
        speed = speed(for: item)
        pausedAt = nil
        problem = nil
        isPlaying = autoplay
        ignoreTimeUntil = .distantPast
        if autoplay { willPlay?(item) }
        engine.load(EngineRequest(url: item.url, start: position, speed: speed, isMusic: item.mode == .music, autoplay: autoplay))
        isLoaded = true
        saveQueue()
        announce()
    }

    private func speed(for item: MediaItem) -> Double {
        library.speed(for: item) ?? (item.mode == .music ? 1 : settings.defaultSpeed)
    }

    // MARK: Controls

    func toggle() { isPlaying ? pause() : resume() }

    func resume() {
        guard let item else { return }
        problem = nil
        guard isLoaded else { begin(item); return }
        if settings.smartRewind, item.mode == .podcast, let pausedAt {
            let back = SmartRewind.seconds(after: Date.now.timeIntervalSince(pausedAt))
            if back > 0 { seek(to: max(0, position - back)) }
        }
        pausedAt = nil
        isPlaying = true
        willPlay?(item)
        engine.play()
        announce()
    }

    func pause() {
        guard isPlaying else { return }
        isPlaying = false
        pausedAt = .now
        engine.pause()
        rememberCurrent()
        library.saveNow()
        announce()
    }

    func seek(to time: Double) {
        let target = max(0, duration > 0 ? min(time, duration - 0.5) : time)
        position = target
        if isLoaded {
            ignoreTimeUntil = .now.addingTimeInterval(0.4)
            engine.seek(to: target)
        }
        sleep.moveChapterEnd(to: item?.chapterEnd(at: target))
        rememberCurrent()
        announce()
    }

    func skipBack() { seek(to: position - Double(settings.skipBack)) }
    func skipForward() { seek(to: position + Double(settings.skipForward)) }

    func setSpeed(_ value: Double) {
        guard let item else { return }
        speed = min(max(0.5, (value * 20).rounded() / 20), maxSpeed)
        library.setSpeed(speed, for: item)
        engine.setSpeed(speed)
        announce()
    }

    func next() {
        guard !upNext.isEmpty else { return }
        advance(autoplay: isPlaying)
    }

    func previous() {
        if position > 5 || history.isEmpty { seek(to: 0); return }
        let id = history.removeLast()
        guard let item = library.items[id] else { return }
        rememberCurrent()
        if let currentID { upNext.insert(currentID, at: 0) }
        begin(item, autoplay: isPlaying)
    }

    /// Closes the player and forgets what was loaded, keeping its position.
    func stop() {
        rememberCurrent()
        unload()
        isPlaying = false
        isBuffering = false
        cancelSleep()
        currentID = nil
        upNext = []
        saveQueue()
        library.saveNow()
        announce()
    }

    // MARK: Queue

    var queue: [MediaItem] { upNext.compactMap { library.items[$0] } }

    func playNext(_ items: [MediaItem]) {
        var items = items
        // With nothing in the player the first one goes there.
        if currentID == nil, !items.isEmpty { enqueue(items.removeFirst(), at: 0) }
        items.reversed().forEach { enqueue($0, at: 0) }
    }

    func addToQueue(_ items: [MediaItem]) { items.forEach { enqueue($0, at: upNext.count) } }

    private func enqueue(_ item: MediaItem, at index: Int) {
        if library.items[item.id] == nil { library.put(item) }
        guard currentID != nil else { begin(item, autoplay: false); return }
        guard item.id != currentID else { return }
        let earlier = upNext.prefix(index).contains(item.id) ? 1 : 0
        upNext.removeAll { $0 == item.id }
        upNext.insert(item.id, at: max(0, index - earlier))
        saveQueue()
    }

    func removeFromQueue(at offsets: IndexSet) { upNext.remove(atOffsets: offsets); saveQueue() }
    func moveQueue(from: IndexSet, to: Int) { upNext.move(fromOffsets: from, toOffset: to); saveQueue() }
    func clearQueue() { upNext = []; saveQueue() }

    func playFromQueue(_ id: String) {
        guard let index = upNext.firstIndex(of: id), let item = library.items[id] else { return }
        rememberCurrent()
        if let currentID { history.append(currentID) }
        upNext.removeSubrange(...index)
        begin(item)
    }

    func setShuffled(_ on: Bool) {
        isShuffled = on
        if on { upNext.shuffle() }
        else if let currentID, let index = wholeList.firstIndex(of: currentID) { upNext = Array(wholeList[(index + 1)...]) }
        saveQueue()
    }

    private func saveQueue() {
        library.upNext = upNext
        library.currentID = currentID
    }

    /// Moves on to the next item that still exists.
    private func advance(autoplay: Bool) {
        rememberCurrent()
        if let currentID { history = (history + [currentID]).suffix(50) }
        while !upNext.isEmpty {
            if let item = library.items[upNext.removeFirst()] { begin(item, autoplay: autoplay); return }
        }
    }

    /// Call before deleting an item.
    func itemWillBeDeleted(_ id: String) {
        if id == currentID { stop() }
        upNext.removeAll { $0 == id }
        history.removeAll { $0 == id }
        wholeList.removeAll { $0 == id }
        saveQueue()
    }

    /// Files that went to another folder have new ids.
    func filesMoved(_ ids: [String: String]) {
        func now(_ id: String) -> String { ids[id] ?? id }
        upNext = upNext.map(now)
        history = history.map(now)
        wholeList = wholeList.map(now)
        sleep.itemID = sleep.itemID.map(now)
        if let old = currentID, now(old) != old {
            currentID = now(old)
            // The engine still reads the file at its old place.
            if isLoaded, let item {
                engine.load(EngineRequest(url: item.url, start: position, speed: speed, isMusic: item.mode == .music, autoplay: isPlaying))
            }
        }
        saveQueue()
        announce()
    }

    // MARK: Bookmarks

    func addBookmark(note: String = "") {
        guard let currentID else { return }
        library.update(currentID) {
            $0.bookmarks.append(Bookmark(time: position, note: note))
            $0.bookmarks.sort { $0.time < $1.time }
        }
    }

    // MARK: Sleep timer

    func startSleep(minutes: Double) {
        sleep.fades = settings.sleepFade
        sleep.start(minutes: minutes, itemID: currentID, at: position)
        sleepChanged()
    }

    func startSleepAtItemEnd() {
        sleep.startEndOfItem(itemID: currentID, at: position)
        sleepChanged()
    }

    func startSleepAtChapterEnd() {
        guard let end = item?.chapterEnd(at: position) else { return }
        sleep.startEndOfChapter(end, itemID: currentID, at: position)
        sleepChanged()
    }

    func extendSleep(minutes: Double = 10) {
        guard sleep.mode == .countdown else { return }
        sleep.extend(minutes: minutes)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        sleepChanged()
    }

    func cancelSleep() {
        guard sleep.isActive else { return }
        sleep.cancel()
        sleepChanged()
    }

    private func sleepChanged() {
        engine.setVolume(sleep.volume)
        ticker?.invalidate()
        ticker = nil
        shake.stop()
        if sleep.isActive {
            lastTick = .now
            let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            RunLoop.main.add(timer, forMode: .common)
            ticker = timer
        }
        announce()
    }

    private func tick() {
        let elapsed = min(5, Date.now.timeIntervalSince(lastTick))
        lastTick = .now
        switch sleep.tick(elapsed: elapsed, isPlaying: isPlaying && !isBuffering, position: position) {
        case .none: break
        case .volume(let volume): engine.setVolume(volume)
        case .stop: fallAsleep()
        }
        if settings.shakeToExtend, sleep.isInLastMinute, isPlaying { shake.start() } else { shake.stop() }
    }

    private func fallAsleep() {
        if let currentID {
            library.sleepRecord = SleepRecord(
                itemID: currentID, startPosition: sleep.itemID == currentID ? sleep.startPosition : 0,
                stopPosition: position, date: .now)
        }
        pause()
        cancelSleep()
    }

    // MARK: Engine

    private func unload() {
        isLoaded = false
        engine.unload()
    }

    private func handle(_ event: EngineEvent) {
        guard isLoaded, let currentID else { return }
        switch event {
        case .time(let time):
            guard Date.now >= ignoreTimeUntil else { return }
            let step = time - position
            if isPlaying, step > 0, step < 5 { library.addListening(step / speed) }
            position = time
            if Date.now.timeIntervalSince(lastSave) > 10 { rememberCurrent() }
            if isPlaying, Date.now.timeIntervalSince(lastAnnouncement) > 60 { announce() }
        case .duration(let length):
            guard abs(length - duration) > 0.5 else { return }
            duration = length
            library.update(currentID) { $0.duration = length }
            announce()
        case .playing(let playing):
            guard playing != isPlaying else { return }
            // The system paused it: a call, another app, or headphones pulled out.
            isPlaying = playing
            if playing { if let item { willPlay?(item) } } else { pausedAt = .now; rememberCurrent() }
            announce()
        case .buffering(let waiting):
            guard waiting != isBuffering else { return }
            isBuffering = waiting
        case .ended: finished(currentID)
        case .failed(let message):
            isPlaying = false
            isBuffering = false
            problem = message
            rememberCurrent()
            // Load afresh on the next try.
            unload()
            announce()
        }
    }

    private func finished(_ id: String) {
        let repeatMode = item?.mode == .music ? self.repeatMode : .off
        if repeatMode == .one, sleep.mode != .endOfItem {
            position = 0
            engine.seek(to: 0)
            engine.play()
            announce()
            return
        }
        isPlaying = false
        library.update(id) {
            $0.isFinished = $0.mode == .podcast
            $0.position = 0
        }
        position = 0
        pausedAt = nil
        if sleep.mode == .endOfItem {
            library.sleepRecord = SleepRecord(itemID: id, startPosition: sleep.startPosition, stopPosition: duration, date: .now)
            cancelSleep()
            endOfQueue()
            return
        }
        if repeatMode == .all, upNext.isEmpty, wholeList.count > 1 {
            upNext = isShuffled ? wholeList.shuffled() : wholeList
        }
        if upNext.isEmpty { endOfQueue() } else { advance(autoplay: true) }
    }

    /// Nothing follows. The finished item stays in view, ready to start again.
    private func endOfQueue() {
        unload()
        library.saveNow()
        announce()
    }

    private func announce() {
        lastAnnouncement = .now
        onChange?()
    }

    func rememberCurrent() {
        guard let currentID, isLoaded else { return }
        lastSave = .now
        library.update(currentID) {
            $0.position = position
            $0.lastPlayedAt = .now
        }
    }
}

enum SmartRewind {
    static func seconds(after pause: TimeInterval) -> Double {
        switch pause {
        case ..<30: 0
        case ..<600: 3
        case ..<3600: 10
        case ..<86400: 20
        default: 30
        }
    }
}
