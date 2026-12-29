import Foundation
import Observation

/// Everything the app remembers: the files with their progress, playlists, speeds and the queue.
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
    private(set) var playlists: [Playlist] = [] { didSet { playlistsFile.save(playlists) } }
    /// Set when the sleep timer last stopped playback, to offer going back.
    var sleepRecord: SleepRecord? { didSet { saveSoon() } }

    @ObservationIgnored var upNext: [String] = [] { didSet { saveSoon() } }
    @ObservationIgnored var currentID: String? { didSet { saveSoon() } }
    @ObservationIgnored private var speeds: [String: Double] = [:]
    /// Seconds listened, by day ("2026-01-31").
    @ObservationIgnored private(set) var listening: [String: Double] = [:]

    @ObservationIgnored private let file: JSONFile<Snapshot>
    @ObservationIgnored private let playlistsFile: JSONFile<[Playlist]>
    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    init(folder: URL = Folders.support) {
        file = JSONFile(url: folder.appending(path: "library.json"))
        playlistsFile = JSONFile(url: folder.appending(path: "playlists.json"))
        if let saved = file.load() {
            items = saved.items
            speeds = saved.speeds
            upNext = saved.upNext
            currentID = saved.currentID
            sleepRecord = saved.sleepRecord
            listening = saved.listening
        }
        if let saved = playlistsFile.load() { playlists = saved }
    }

    // MARK: Lists

    func files(_ mode: ListenMode? = nil) -> [MediaItem] {
        items.values.filter { mode == nil || $0.mode == mode }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    var inProgress: [MediaItem] {
        items.values.filter(\.isStarted).sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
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
        for list in playlists where list.items.contains(id) { update(list.id) { $0.items.removeAll { $0 == id } } }
        saveSoon()
    }

    /// Puts moved files, by their old ids, in the place of the old ones.
    func replace(_ moved: [String: MediaItem]) {
        for (id, item) in moved {
            if !item.collection.isEmpty, speeds[item.speedKey] == nil { speeds[item.speedKey] = items[id].flatMap(speed(for:)) }
            items[id] = nil
        }
        for item in moved.values { items[item.id] = item }
        if playlists.contains(where: { $0.items.contains { moved[$0] != nil } }) {
            playlists = playlists.map { list in
                var list = list
                list.items = list.items.map { moved[$0]?.id ?? $0 }
                return list
            }
        }
        if let id = sleepRecord?.itemID, let item = moved[id] { sleepRecord?.itemID = item.id }
        saveNow()
    }

    // MARK: Playlists

    func playlist(_ id: UUID) -> Playlist? { playlists.first { $0.id == id } }
    func items(in playlist: Playlist) -> [MediaItem] { playlist.items.compactMap { items[$0] } }

    /// Adds a new playlist, or puts a changed one in its place.
    func put(_ playlist: Playlist) {
        if let index = playlists.firstIndex(where: { $0.id == playlist.id }) { playlists[index] = playlist }
        else { playlists.insert(playlist, at: 0) }
    }

    func update(_ id: UUID, _ change: (inout Playlist) -> Void) {
        guard var list = playlist(id) else { return }
        change(&list)
        put(list)
    }

    /// Adds files at the end, without those that are in it already.
    func add(_ files: [MediaItem], to id: UUID) {
        update(id) { list in list.items += files.map(\.id).filter { !list.items.contains($0) } }
    }

    func deletePlaylist(_ id: UUID) { playlists.removeAll { $0.id == id } }

    // MARK: Speeds and listening time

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
        file.save(Snapshot(items: items, speeds: speeds, upNext: upNext, currentID: currentID,
                                sleepRecord: sleepRecord, listening: listening))
    }
}
