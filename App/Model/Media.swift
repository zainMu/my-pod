import Foundation

/// How an item behaves. A podcast resumes where it stopped and skips by seconds;
/// music starts from the beginning and skips by track.
enum ListenMode: String, Codable, CaseIterable {
    case podcast, music
    var name: String { self == .podcast ? "بودكاست" : "موسيقى" }
}

enum MediaSource: Codable, Hashable {
    /// Relative to the Documents folder, whose absolute path changes with every update.
    case file(path: String)
    case stream(url: URL)
    case youtube(videoID: String)
}

enum Artwork: Codable, Hashable {
    /// A file in the artwork folder.
    case stored(String)
    case remote(URL)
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
    let id: String
    var title: String
    var author = ""
    /// The folder, album or show it belongs to.
    var collection = ""
    var source: MediaSource
    var mode = ListenMode.podcast
    var artwork: Artwork?
    var duration: Double = 0
    var position: Double = 0
    var isFinished = false
    var addedAt = Date.now
    var lastPlayedAt: Date?
    var publishedAt: Date?
    var summary = ""
    var chapters: [Chapter] = []
    var bookmarks: [Bookmark] = []
    var showID: String?
    /// The name of the downloaded file, if there is one.
    var download: String?

    var isFile: Bool { if case .file = source { true } else { false } }
    var isYouTube: Bool { if case .youtube = source { true } else { false } }
    var videoID: String? { if case .youtube(let id) = source { id } else { nil } }
    var filePath: String? { if case .file(let path) = source { path } else { nil } }

    var progress: Double { duration > 0 ? min(1, max(0, position / duration)) : 0 }
    var isStarted: Bool { mode == .podcast && !isFinished && position > 5 }
    /// What shares a listening speed: all the episodes of a show, or the files of a folder.
    var speedKey: String { showID ?? (collection.isEmpty ? mode.rawValue : collection) }

    /// Where playback should begin.
    var resumePosition: Double {
        guard isStarted, duration == 0 || position < duration - 5 else { return 0 }
        return position
    }

    /// The address to play from: the downloaded copy when there is one.
    var audioURL: URL? {
        if let download {
            let url = Folders.downloads.appending(path: download)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        switch source {
        case .file(let path): return Folders.documents.appending(path: path)
        case .stream(let url): return url
        case .youtube: return nil
        }
    }

    func chapter(at time: Double) -> Chapter? { chapters.last { $0.start <= time + 0.25 } }

    func chapterEnd(at time: Double) -> Double? {
        guard !chapters.isEmpty else { return nil }
        return chapters.first { $0.start > time + 0.25 }?.start ?? (duration > 0 ? duration : nil)
    }

    static func fileID(_ path: String) -> String { "file:" + path.precomposedStringWithCanonicalMapping.fingerprint }
    static func videoItemID(_ videoID: String) -> String { "yt:" + videoID }
}

struct Episode: Codable, Hashable, Identifiable {
    let id: String
    var title: String
    var summary = ""
    var publishedAt: Date?
    var duration: Double = 0
    var audioURL: URL?
    var videoID: String?
    var artworkURL: URL?
}

/// Something that keeps publishing: a podcast feed, a YouTube channel or a YouTube playlist.
struct Show: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case podcast, youtube }
    /// The address of its feed.
    let id: String
    var kind: Kind
    var title: String
    var author = ""
    var summary = ""
    var artworkURL: URL?
    var episodes: [Episode] = []
    var refreshedAt: Date?

    func item(for episode: Episode) -> MediaItem? {
        let source: MediaSource
        if let videoID = episode.videoID { source = .youtube(videoID: videoID) }
        else if let url = episode.audioURL { source = .stream(url: url) }
        else { return nil }
        return MediaItem(
            id: episode.videoID.map(MediaItem.videoItemID) ?? "ep:" + (id + "|" + episode.id).fingerprint,
            title: episode.title, author: title, collection: title, source: source,
            artwork: (episode.artworkURL ?? artworkURL).map(Artwork.remote),
            duration: episode.duration, publishedAt: episode.publishedAt, summary: episode.summary,
            chapters: DescriptionChapters.find(in: episode.summary), showID: id)
    }

    /// Adds what is new in a fresh copy of the feed. YouTube feeds only hold the
    /// latest 15 videos, so older ones that were already known are kept.
    func merged(with fresh: Show) -> Show {
        var result = fresh
        let known = Set(fresh.episodes.map(\.id))
        result.episodes += episodes.filter { !known.contains($0.id) }
        result.episodes.sort { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
        result.episodes = Array(result.episodes.prefix(600))
        return result
    }
}

/// Many descriptions list their chapters as lines such as "12:30 The second topic".
enum DescriptionChapters {
    static func find(in text: String) -> [Chapter] {
        let line = /^[\s\-–•*(\[]*((?:\d{1,2}:)?\d{1,2}:\d{2})[\])\s\-–—:|.]*(.*?)\s*$/
        var found: [Chapter] = []
        for part in text.split(whereSeparator: \.isNewline) {
            guard let match = String(part).firstMatch(of: line), !match.2.isEmpty else { continue }
            let start = match.1.split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
            // A list of chapters only goes forward. Anything else is a time in a sentence.
            if let last = found.last, start <= last.start { return [] }
            found.append(Chapter(title: String(match.2), start: start))
        }
        return found.count >= 2 && found[0].start < 60 ? found : []
    }
}
