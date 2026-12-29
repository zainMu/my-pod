import Observation
import SwiftUI

enum AppTab: String { case home, library, search }

/// Builds the parts of the app and connects them.
@MainActor @Observable
final class AppModel {
    let settings: AppSettings
    let library: Library
    let player: Player
    let files: FileLibrary

    var tab = AppTab.home
    var isPlayerShown = false
    var notice: String?

    @ObservationIgnored private let controls: SystemControls
    @ObservationIgnored private let island: IslandController

    init() {
        let settings = AppSettings()
        OldVersion.clean()
        let library = Library()
        let player = Player(library: library, settings: settings, engine: AudioEngine())
        let controls = SystemControls(player: player)
        let island = IslandController(player: player)
        self.settings = settings
        self.library = library
        self.player = player
        self.controls = controls
        self.island = island
        files = FileLibrary(library: library)
        player.willPlay = { controls.prepareSession(for: $0) }
        player.onChange = { controls.update(); island.update() }
        applyVoiceBoost()
    }

    func applyVoiceBoost() { VoiceBoost.gain = settings.voiceBoost ? VoiceBoost.boosted : 1 }
    func refreshIsland() { island.update() }

    // MARK: Playing

    func play(_ item: MediaItem, in list: [MediaItem] = [], from start: Double? = nil) {
        player.play(item, in: list, from: start)
    }

    func returnToSleepStart(_ record: SleepRecord, at position: Double) {
        guard let item = library.items[record.itemID] else { return }
        library.sleepRecord = nil
        play(item, from: position)
    }

    func delete(_ item: MediaItem) {
        player.itemWillBeDeleted(item.id)
        files.delete(item)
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

    /// A file opened from another app.
    func open(_ url: URL) {
        guard url.isFileURL else { return }
        Task {
            do {
                try await files.add([url], as: .podcast)
                if url.deletingLastPathComponent().lastPathComponent == "Inbox" { try? FileManager.default.removeItem(at: url) }
                let item = library.items[MediaItem.fileID(url.lastPathComponent)]
                if let item { play(item); isPlayerShown = true }
            } catch { notice = Failure.text(for: error) }
        }
    }

    func sceneChanged(to phase: ScenePhase) {
        switch phase {
        case .active:
            Task { await files.rescan() }
            controls.update()
            island.update()
        case .background:
            player.rememberCurrent()
            library.saveNow()
        default: break
        }
    }
}
