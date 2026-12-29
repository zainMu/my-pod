import ActivityKit
import AppIntents
import Foundation

/// What the Dynamic Island and the lock screen show while something is playing.
struct PlaybackAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var subtitle: String
        var isPlaying: Bool
        var position: Double
        var duration: Double
        var speed: Double
        var updatedAt: Date
        /// When the sleep timer will stop playback. Only set while it is counting.
        var sleepEnd: Date?
        /// Shown when the sleep timer has no clock to count, such as "نهاية الحلقة".
        var sleepNote: String?
        var skipBack: Int
        var skipForward: Int
        /// A tiny JPEG. The whole state has to stay under 4 KB.
        var cover: Data?

        /// The stretch of real time the item covers at the current speed, which the
        /// system uses to move the bar without the app sending updates.
        var span: ClosedRange<Date>? {
            guard isPlaying, duration > 1, speed > 0, position < duration else { return nil }
            return updatedAt.addingTimeInterval(-position / speed)...updatedAt.addingTimeInterval((duration - position) / speed)
        }

        /// What to show when the app stopped reporting while it was playing.
        var halted: ContentState {
            var state = self
            if isPlaying, duration > 0 { state.position = min(duration, position + Date.now.timeIntervalSince(updatedAt) * speed) }
            state.isPlaying = false
            state.sleepEnd = nil
            state.sleepNote = nil
            return state
        }

        var progress: Double { duration > 0 ? min(1, max(0, position / duration)) : 0 }

        var sleepSpan: ClosedRange<Date>? {
            guard isPlaying, let sleepEnd, sleepEnd > updatedAt else { return nil }
            return updatedAt...sleepEnd
        }
    }
}

enum IslandCommand { case toggle, back, forward, moreSleep }

/// The buttons of the Dynamic Island run inside the app, which sets `handler`.
@MainActor
final class IslandCommands {
    static let shared = IslandCommands()
    var handler: ((IslandCommand) -> Void)?
}

struct TogglePlaybackIntent: AudioPlaybackIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "تشغيل أو إيقاف"
    static let isDiscoverable = false
    @MainActor func perform() async throws -> some IntentResult {
        IslandCommands.shared.handler?(.toggle)
        return .result()
    }
}

struct SkipBackIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "رجوع"
    static let isDiscoverable = false
    @MainActor func perform() async throws -> some IntentResult {
        IslandCommands.shared.handler?(.back)
        return .result()
    }
}

struct SkipForwardIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "تقديم"
    static let isDiscoverable = false
    @MainActor func perform() async throws -> some IntentResult {
        IslandCommands.shared.handler?(.forward)
        return .result()
    }
}

struct MoreSleepIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "تمديد مؤقت النوم"
    static let isDiscoverable = false
    @MainActor func perform() async throws -> some IntentResult {
        IslandCommands.shared.handler?(.moreSleep)
        return .result()
    }
}
