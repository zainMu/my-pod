import Observation
import SwiftUI

enum AppTab: String { case home, library, podcasts, youtube, search }

/// Builds the parts of the app and connects them.
@MainActor @Observable
final class AppModel {
    let settings: AppSettings
    let library: Library
    let player: Player
    let files: FileLibrary
    let downloads: Downloader
    let podcasts: PodcastService
    let youtube: YouTubeService

    var tab = AppTab.home
    var isPlayerShown = false
    var notice: String?

    @ObservationIgnored let videoEngine: YouTubeEngine
    @ObservationIgnored private let controls: SystemControls
    @ObservationIgnored private let island: IslandController

    init() {
        let settings = AppSettings()
        let library = Library()
        let videoEngine = YouTubeEngine()
        let player = Player(library: library, settings: settings, audio: AudioEngine(), youtube: videoEngine)
        let controls = SystemControls(player: player)
        let island = IslandController(player: player)
        let podcasts = PodcastService(library: library)
        self.settings = settings
        self.library = library
        self.videoEngine = videoEngine
        self.player = player
        self.controls = controls
        self.island = island
        self.podcasts = podcasts
        files = FileLibrary(library: library)
        downloads = Downloader(library: library)
        youtube = YouTubeService(podcasts: podcasts)
        player.willPlay = { controls.prepareSession(for: $0) }
        player.onChange = { controls.update(); island.update() }
        applyVoiceBoost()
    }

    func applyVoiceBoost() { VoiceBoost.gain = settings.voiceBoost ? VoiceBoost.boosted : 1 }
    func refreshIsland() { island.update() }

    // MARK: Playing

    /// Starts an item. Videos open the player, because they have to be seen.
    func play(_ item: MediaItem, in list: [MediaItem] = [], from start: Double? = nil) {
        player.play(item, in: list, from: start)
        guard let videoID = item.videoID else { return }
        isPlayerShown = true
        if item.author.isEmpty { Task { await nameVideo(videoID) } }
    }

    func play(_ episode: Episode, of show: Show) {
        guard let item = library.item(for: episode, of: show) else { return }
        // Feeds list the newest first. Listening goes on from this episode towards the newest.
        let index = show.episodes.firstIndex { $0.id == episode.id } ?? 0
        let list = show.episodes[max(0, index - 40)...index].reversed().compactMap { library.item(for: $0, of: show) }
        play(item, in: list)
    }

    func returnToSleepStart(_ record: SleepRecord, at position: Double) {
        guard let item = library.items[record.itemID] else { return }
        library.sleepRecord = nil
        play(item, from: position)
    }

    func delete(_ item: MediaItem) {
        player.itemWillBeDeleted(item.id)
        if item.download != nil { downloads.remove(item) }
        if item.isFile { files.delete(item) } else { library.forget(item.id) }
    }

    // MARK: Adding

    func addFiles(_ urls: [URL], as mode: ListenMode, moving: Bool) {
        Task {
            do {
                let added = try await files.add(urls, as: mode, moving: moving)
                notice = "أُضيف \(Format.files(added.count))." + (added.failed > 0 ? " وتعذّرت إضافة \(Format.files(added.failed))." : "")
            } catch { notice = Failure.text(for: error) }
        }
    }

    /// Saves a video in the YouTube list and plays it.
    func addVideo(_ id: String, start: Double = 0) {
        var item = library.items[MediaItem.videoItemID(id)] ?? youtube.newVideo(id)
        item.showID = nil
        library.put(item)
        play(item, from: start > 0 ? start : nil)
    }

    /// The video is open by now, so a slow connection only holds up its title. If that never comes,
    /// it is asked for again the next time, and the player itself says why a video cannot play.
    private func nameVideo(_ id: String) async {
        guard let details = try? await youtube.details(id) else { return }
        library.update(MediaItem.videoItemID(id)) {
            $0.title = details.title
            $0.author = details.author
        }
    }

    /// Files opened from other apps, and links such as mypod://add?url=https://youtu.be/…
    func open(_ url: URL) {
        if url.isFileURL {
            Task {
                do {
                    try await files.add([url], as: .podcast)
                    if url.deletingLastPathComponent().lastPathComponent == "Inbox" { try? FileManager.default.removeItem(at: url) }
                    let item = library.items[MediaItem.fileID(url.lastPathComponent)]
                    if let item { play(item); isPlayerShown = true }
                } catch { notice = Failure.text(for: error) }
            }
            return
        }
        guard url.scheme == "mypod",
              let link = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value else { return }
        tab = .search
        pendingSearch = link
    }

    /// Text for the search page to pick up.
    var pendingSearch: String?

    func sceneChanged(to phase: ScenePhase) {
        switch phase {
        case .active:
            Task { await files.rescan() }
            Task { await podcasts.refresh() }
            controls.update()
            island.update()
        case .background:
            player.rememberCurrent()
            library.saveNow()
        default: break
        }
    }
}
