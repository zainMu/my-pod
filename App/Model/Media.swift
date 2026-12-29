import Foundation

/// How an item behaves. A podcast resumes where it stopped and skips by seconds;
/// music starts from the beginning and skips by track.
enum ListenMode: String, Codable, CaseIterable {
    case podcast, music
    var name: String { self == .podcast ? "بودكاست" : "موسيقى" }
}

/// An enum with one case, because version 1.0 saved more kinds and its libraries must still open.
enum MediaSource: Codable, Hashable {
    /// Relative to the Documents folder, whose absolute path changes with every update.
    case file(path: String)
}

enum Artwork: Codable, Hashable {
    /// A file in the artwork folder.
    case stored(String)
}

struct Chapter: Codable, Hashable, Identifiable {
    var title: String
    var start: Double
    var id: Double { start }
}

struct Bookmark: Codable, Hashable, Identifiable {
    var id = UUID()
    var time: Double
    var note = ""
    var createdAt = Date.now
}

struct MediaItem: Codable, Hashable, Identifiable {
    /// Made from the path, so that a file found again is the same one.
    private(set) var id: String
    var title: String
    var author = ""
    /// The folder or album it belongs to.
    var collection = ""
    var source: MediaSource
    var mode = ListenMode.podcast
    var artwork: Artwork?
    var duration: Double = 0
    var position: Double = 0
    var isFinished = false
    var addedAt = Date.now
    var lastPlayedAt: Date?
    var chapters: [Chapter] = []
    var bookmarks: [Bookmark] = []

    var path: String { switch source { case .file(let path): path } }
    var url: URL { Folders.documents.appending(path: path) }

    var progress: Double { duration > 0 ? min(1, max(0, position / duration)) : 0 }
    var isStarted: Bool { mode == .podcast && !isFinished && position > 5 }
    /// What shares a listening speed: the files of a folder.
    var speedKey: String { collection.isEmpty ? mode.rawValue : collection }

    /// Where playback should begin.
    var resumePosition: Double {
        guard isStarted, duration == 0 || position < duration - 5 else { return 0 }
        return position
    }

    func chapter(at time: Double) -> Chapter? { chapters.last { $0.start <= time + 0.25 } }

    func chapterEnd(at time: Double) -> Double? {
        guard !chapters.isEmpty else { return nil }
        return chapters.first { $0.start > time + 0.25 }?.start ?? (duration > 0 ? duration : nil)
    }

    func moved(to path: String, in collection: String) -> MediaItem {
        var item = self
        item.id = Self.fileID(path)
        item.source = .file(path: path)
        item.collection = collection
        return item
    }

    static func fileID(_ path: String) -> String { "file:" + path.precomposedStringWithCanonicalMapping.fingerprint }
}

/// Files in an order the user chose. The files themselves stay where they are.
struct Playlist: Codable, Hashable, Identifiable {
    var id = UUID()
    var name = ""
    var items: [String] = []
}
