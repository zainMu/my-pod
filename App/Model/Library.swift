import Foundation
import Observation

/// Everything the app remembers: items with their progress, followed shows, speeds and the queue.
@MainActor @Observable
final class Library {
    private struct Snapshot: Codable {
        var items: [String: MediaItem]
        var speeds: [String: Double]
        var upNext: [String]
        var currentID: String?
        var sleepRecord: SleepRecord?
        var listening: [String: Double]
    }

    private(set) var items: [String: MediaItem] = [:]
    private(set) var shows: [Show] = []
    /// Set when the sleep timer last stopped playback, to offer going back.
    var sleepRecord: SleepRecord? { didSet { saveSoon() } }

    @ObservationIgnored var upNext: [String] = [] { didSet { saveSoon() } }
    @ObservationIgnored var currentID: String? { didSet { saveSoon() } }
    @ObservationIgnored private var speeds: [String: Double] = [:]
    /// Seconds listened, by day ("2026-01-31").
    @ObservationIgnored private(set) var listening: [String: Double] = [:]

    @ObservationIgnored private let itemsFile: JSONFile<Snapshot>
    @ObservationIgnored private let showsFile: JSONFile<[Show]>
    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    init(folder: URL = Folders.support) {
        itemsFile = JSONFile(url: folder.appending(path: "library.json"))
        showsFile = JSONFile(url: folder.appending(path: "shows.json"))
        if let saved = itemsFile.load() {
            items = saved.items
            speeds = saved.speeds
            upNext = saved.upNext
            currentID = saved.currentID
            sleepRecord = saved.sleepRecord
            listening = saved.listening
        }
        shows = showsFile.load() ?? []
    }

    // MARK: Lists

    func files(_ mode: ListenMode? = nil) -> [MediaItem] {
        items.values.filter { $0.isFile && (mode == nil || $0.mode == mode) }
            .sorted { ($0.filePath ?? "").localizedStandardCompare($1.filePath ?? "") == .orderedAscending }
    }

    /// Videos the user added one by one, newest first.
    var savedVideos: [MediaItem] {
        items.values.filter { $0.isYouTube && $0.showID == nil }.sorted { $0.addedAt > $1.addedAt }
    }

    var inProgress: [MediaItem] {
        items.values.filter(\.isStarted).sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
    }

    var downloads: [MediaItem] {
        items.values.filter { $0.download != nil }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    func shows(_ kind: Show.Kind) -> [Show] { shows.filter { $0.kind == kind } }
    func show(_ id: String) -> Show? { shows.first { $0.id == id } }

    /// The item for an episode, with its saved progress if it was played before.
    func item(for episode: Episode, of show: Show) -> MediaItem? {
        guard let fresh = show.item(for: episode) else { return nil }
        guard var known = items[fresh.id] else { return fresh }
        known.title = fresh.title
        known.source = fresh.source
        known.artwork = fresh.artwork
        known.summary = fresh.summary
        if !fresh.chapters.isEmpty { known.chapters = fresh.chapters }
        if known.duration == 0 { known.duration = fresh.duration }
        return known
    }

    // MARK: Changes

    func put(_ item: MediaItem) {
        guard items[item.id] != item else { return }
        items[item.id] = item
        saveSoon()
    }

    func update(_ id: String, _ change: (inout MediaItem) -> Void) {
        guard var item = items[id] else { return }
        change(&item)
        put(item)
    }

    func forget(_ id: String) {
        guard items.removeValue(forKey: id) != nil else { return }
        saveSoon()
    }

    func follow(_ show: Show) {
        if let index = shows.firstIndex(where: { $0.id == show.id }) { shows[index] = show }
        else { shows.insert(show, at: 0) }
        showsFile.save(shows)
    }

    func unfollow(_ id: String) {
        shows.removeAll { $0.id == id }
        showsFile.save(shows)
    }

    func speed(for item: MediaItem) -> Double? { speeds[item.speedKey] }

    func setSpeed(_ speed: Double, for item: MediaItem) {
        speeds[item.speedKey] = speed
        saveSoon()
    }

    func addListening(_ seconds: Double, on date: Date = .now) {
        listening[Self.dayKey(date), default: 0] += seconds
    }

    func listened(lastDays days: Int, before date: Date = .now) -> Double {
        (0..<days).reduce(0) { total, back in
            let day = Calendar.current.date(byAdding: .day, value: -back, to: date) ?? date
            return total + (listening[Self.dayKey(day)] ?? 0)
        }
    }

    private static func dayKey(_ date: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    // MARK: Saving

    private func saveSoon() {
        guard pendingSave == nil else { return }
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        itemsFile.save(Snapshot(items: items, speeds: speeds, upNext: upNext, currentID: currentID,
                                sleepRecord: sleepRecord, listening: listening))
    }
}
