import Foundation
import Observation

struct SleepRecord: Codable, Equatable {
    var itemID: String
    /// Where the timer was set: the last place the user was surely awake.
    var startPosition: Double
    var stopPosition: Double
    var date: Date
}

/// Counts listening time, not clock time: a pause stops the countdown too.
@MainActor @Observable
final class SleepTimer {
    enum Mode: Equatable {
        case countdown
        case endOfItem
        case endOfChapter(at: Double)
    }

    enum Action: Equatable { case none, volume(Float), stop }

    private(set) var mode: Mode?
    private(set) var remaining: Double = 0
    private(set) var total: Double = 0
    private(set) var startPosition: Double = 0
    private(set) var itemID: String?

    static let fadeLength: Double = 30
    @ObservationIgnored var fades = true

    var isActive: Bool { mode != nil }
    var isInLastMinute: Bool { mode == .countdown && remaining <= 60 }

    var note: String? {
        switch mode {
        case .endOfItem: "عند نهاية المقطع"
        case .endOfChapter: "عند نهاية الفصل"
        default: nil
        }
    }

    func start(minutes: Double, itemID: String?, at position: Double) {
        begin(.countdown, itemID, position)
        remaining = minutes * 60
        total = remaining
    }

    func startEndOfItem(itemID: String?, at position: Double) { begin(.endOfItem, itemID, position) }

    func startEndOfChapter(_ end: Double, itemID: String?, at position: Double) {
        begin(.endOfChapter(at: end), itemID, position)
    }

    private func begin(_ mode: Mode, _ itemID: String?, _ position: Double) {
        self.mode = mode
        self.itemID = itemID
        startPosition = position
        remaining = 0
        total = 0
    }

    func extend(minutes: Double) {
        guard mode == .countdown else { return }
        remaining += minutes * 60
        total = max(total, remaining)
    }

    /// A jump past the end of the chapter means the user picked another chapter to end with.
    func moveChapterEnd(to end: Double?) {
        guard case .endOfChapter = mode, let end else { return }
        mode = .endOfChapter(at: end)
    }

    func cancel() {
        mode = nil
        remaining = 0
        total = 0
    }

    func tick(elapsed: Double, isPlaying: Bool, position: Double) -> Action {
        guard isPlaying, let mode else { return .none }
        switch mode {
        case .endOfItem: return .none
        case .endOfChapter(let end): return position >= end - 0.3 ? .stop : .none
        case .countdown:
            remaining = max(0, remaining - elapsed)
            return remaining == 0 ? .stop : .volume(volume)
        }
    }

    /// Falls gently over the last seconds. Squared, because hearing is not linear.
    var volume: Float {
        guard fades, mode == .countdown, remaining < Self.fadeLength else { return 1 }
        let share = remaining / Self.fadeLength
        return Float(share * share)
    }
}
