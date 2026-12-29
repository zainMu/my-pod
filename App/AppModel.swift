import Observation
import SwiftUI

enum AppTab: String { case home, library, playlists, search }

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
    /// What is being named, new or not, and what was typed so far.
    enum Naming { case playlist(Playlist), folder(String, of: [MediaItem]), file(MediaItem) }
    private(set) var naming: Naming?
    var isNaming = false
    var typedName = ""
    @ObservationIgnored private var whenNamed: () -> Void = {}
    /// The playlist page that is open.
    var openPlaylists: [UUID] = []

    @ObservationIgnored private let controls: SystemControls

    init() {
        let settings = AppSettings()
        OldVersion.clean()
        let library = Library()
        let player = Player(library: library, settings: settings, engine: AudioEngine())
        let controls = SystemControls(player: player)
        self.settings = settings
        self.library = library
        self.player = player
        self.controls = controls
        files = FileLibrary(library: library)
        player.willPlay = { controls.prepareSession(for: $0) }
        player.onChange = { controls.update() }
        files.didMove = { player.filesMoved($0) }
        applyVoiceBoost()
    }

    func applyVoiceBoost() { VoiceBoost.gain = settings.voiceBoost ? VoiceBoost.boosted : 1 }

    // MARK: Playing

    func play(_ item: MediaItem, in list: [MediaItem] = [], isPlaylist: Bool = false, from start: Double? = nil) {
        player.play(item, in: list, isPlaylist: isPlaylist, from: start)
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

    func delete(_ items: [MediaItem]) { items.forEach(delete) }

    /// Puts files in a folder, or outside all folders when it has no name.
    func move(_ items: [MediaItem], to folder: String) {
        Task {
            let failed = await files.move(items, to: folder)
            if failed > 0 { notice = "لم يُنقل \(Format.files(failed))." }
        }
    }

    // MARK: Names

    /// Asks for a name, starting with the one it has. `then` runs once it is saved.
    func askForName(_ naming: Naming, then: @escaping () -> Void = {}) {
        typedName = switch naming {
        case .playlist(let playlist): playlist.name
        case .file(let item): item.title
        case .folder(let name, _): name
        }
        self.naming = naming
        whenNamed = then
        isNaming = true
    }

    func saveName(of naming: Naming) {
        let name = typedName.trimmingCharacters(in: .whitespacesAndNewlines)
        switch naming {
        case .playlist(let playlist): save(playlist, named: name)
        case .folder(_, let items): move(items, to: name.fileName ?? "مجلد جديد")
        case .file(let item): if !name.isEmpty { library.update(item.id) { $0.title = name } }
        }
        whenNamed()
    }

    private func save(_ playlist: Playlist, named name: String) {
        var playlist = playlist
        if !name.isEmpty { playlist.name = name } else if playlist.name.isEmpty { playlist.name = "قائمة تشغيل" }
        let isNew = library.playlist(playlist.id) == nil
        library.put(playlist)
        // An empty one opens, to be filled.
        if isNew, playlist.items.isEmpty { openPlaylists = [playlist.id] }
    }

    // MARK: Adding

    func addFiles(_ urls: [URL], as mode: ListenMode, moving: Bool) {
        Task {
            do {
                let added = try await files.add(urls, as: mode, moving: moving)
                notice = "أُضيف \(Format.files(added.count))." + (added.failed > 0 ? " ولم يُضف \(Format.files(added.failed))." : "")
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
        case .background:
            player.rememberCurrent()
            library.saveNow()
        default: break
        }
    }
}
