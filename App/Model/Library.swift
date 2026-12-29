import Foundation
import Observation

/// Everything the app remembers: the files with their progress, speeds and the queue.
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
    /// Set when the sleep timer last stopped playback, to offer going back.
    var sleepRecord: SleepRecord? { didSet { saveSoon() } }

    @ObservationIgnored var upNext: [String] = [] { didSet { saveSoon() } }
    @ObservationIgnored var currentID: String? { didSet { saveSoon() } }
    @ObservationIgnored private var speeds: [String: Double] = [:]
    /// Seconds listened, by day ("2026-01-31").
    @ObservationIgnored private(set) var listening: [String: Double] = [:]

    @ObservationIgnored private let file: JSONFile<Snapshot>
    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    init(folder: URL = Folders.support) {
        file = JSONFile(url: folder.appending(path: "library.json"))
        if let saved = file.load() {
            items = saved.items
            speeds = saved.speeds
            upNext = saved.upNext
            currentID = saved.currentID
            sleepRecord = saved.sleepRecord
            listening = saved.listening
        }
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
        saveSoon()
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
        file.save(Snapshot(items: items, speeds: speeds, upNext: upNext, currentID: currentID,
                                sleepRecord: sleepRecord, listening: listening))
    }
}
