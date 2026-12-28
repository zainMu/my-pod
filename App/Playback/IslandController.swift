import ActivityKit
import UIKit

/// Keeps the Dynamic Island and the lock screen card in step with the player.
@MainActor
final class IslandController {
    private let player: Player
    private var activity: Activity<PlaybackAttributes>?
    private var work: Task<Void, Never>?
    private var coverFor: String?
    private var cover: Data?

    init(player: Player) {
        self.player = player
        // Take over a card left from before the app was closed instead of adding a second one.
        activity = Activity<PlaybackAttributes>.activities.first
        IslandCommands.shared.handler = { [weak player] command in
            switch command {
            case .toggle: player?.toggle()
            case .back: player?.skipBack()
            case .forward: player?.skipForward()
            case .moreSleep: player?.extendSleep()
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            Self.endAllAndWait()
        }
    }

    func update() {
        guard let item = player.item, wantsCard(for: item) else { end(); return }
        if coverFor != item.id { loadCover(of: item) }
        let state = cardState(for: item)
        // After the item should have ended without news from the app, the card is out of date.
        let left = player.duration > 0 ? (player.duration - player.position) / player.speed : 3600
        let content = ActivityContent(state: state, staleDate: player.isPlaying ? .now.addingTimeInterval(left + 60) : nil)

        if let activity, activity.activityState == .active || activity.activityState == .stale {
            enqueue { await activity.update(content) }
        } else if player.isPlaying, ActivityAuthorizationInfo().areActivitiesEnabled {
            // iOS refuses this while the app is in the background. The next change in the app tries again.
            activity = try? Activity.request(attributes: PlaybackAttributes(), content: content)
        }
    }

    private func wantsCard(for item: MediaItem) -> Bool {
        // A YouTube video pauses when the app closes, so there is nothing to control from outside.
        guard !item.isYouTube else { return false }
        switch player.settings.island {
        case .playing: return player.isPlaying || (activity != nil && !player.isResting)
        case .sleepOnly: return player.sleep.isActive
        case .off: return false
        }
    }

    private func cardState(for item: MediaItem) -> PlaybackAttributes.ContentState {
        PlaybackAttributes.ContentState(
            title: String(item.title.prefix(90)), subtitle: String((player.chapter?.title ?? item.author).prefix(60)),
            isPlaying: player.isPlaying, position: player.position, duration: player.duration, speed: player.speed,
            updatedAt: .now,
            sleepEnd: player.sleep.mode == .countdown ? .now.addingTimeInterval(player.sleep.remaining) : nil,
            sleepNote: player.sleep.note, skipBack: player.settings.skipBack, skipForward: player.settings.skipForward,
            cover: coverFor == item.id ? cover : nil)
    }

    private func loadCover(of item: MediaItem) {
        coverFor = item.id
        cover = nil
        Task {
            let image = await ArtworkStore.shared.image(for: item)
            guard coverFor == item.id else { return }
            cover = Self.thumbnail(of: image)
            update()
        }
    }

    /// Small enough to travel inside the card's 4 KB.
    static func thumbnail(of image: UIImage) -> Data? {
        for side in [72.0, 60, 48, 36] {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let small = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
                let scale = max(side / image.size.width, side / image.size.height)
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
            }
            if let data = small.jpegData(compressionQuality: 0.55), data.count <= 1900 { return data }
        }
        return nil
    }

    private func end() {
        guard let activity else { return }
        self.activity = nil
        enqueue { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    /// One at a time, so an old update never lands after a newer one.
    private func enqueue(_ step: @escaping @Sendable () async -> Void) {
        let earlier = work
        work = Task {
            await earlier?.value
            await step()
        }
    }

    private nonisolated static func endAllAndWait() {
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            for activity in Activity<PlaybackAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 1)
    }
}
