import Foundation

enum YouTubeLink: Equatable {
    case video(id: String, start: Double)
    case playlist(id: String)
    case channel(id: String)
    case handle(String)

    /// Understands what people copy from the YouTube app, the site and share sheets.
    static func parse(_ text: String) -> YouTubeLink? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.wholeMatch(of: /@[\w.\-]{3,40}/) != nil { return .handle(trimmed) }
        // Shared text often has the title before the link.
        guard let link = trimmed.split(whereSeparator: \.isWhitespace).map(String.init).last(where: { $0.lowercased().contains("youtu") }),
              let parts = URLComponents(string: link.lowercased().hasPrefix("http") ? link : "https://" + link),
              let host = parts.host?.lowercased() else { return nil }
        let site = host.replacing(/^(www|m|music)\./, with: "")
        guard ["youtube.com", "youtu.be", "youtube-nocookie.com"].contains(site) else { return nil }
        func query(_ name: String) -> String? { parts.queryItems?.first { $0.name == name }?.value }
        let path = parts.path.split(separator: "/").map(String.init)
        let start = seconds(query("t") ?? query("start") ?? "")

        if site == "youtu.be", let id = path.first, isVideoID(id) { return .video(id: id, start: start) }
        if let id = query("v"), isVideoID(id) { return .video(id: id, start: start) }
        guard let first = path.first else { return nil }
        if ["shorts", "live", "embed", "v"].contains(first), path.count > 1, isVideoID(path[1]) { return .video(id: path[1], start: start) }
        if first == "playlist", let id = query("list"), isListID(id) { return .playlist(id: id) }
        if first == "channel", path.count > 1, path[1].wholeMatch(of: /UC[\w\-]{22}/) != nil { return .channel(id: path[1]) }
        if first.hasPrefix("@") { return .handle(first.removingPercentEncoding ?? first) }
        return nil
    }

    static func isVideoID(_ id: String) -> Bool { id.wholeMatch(of: /[A-Za-z0-9_\-]{11}/) != nil }
    private static func isListID(_ id: String) -> Bool { id.wholeMatch(of: /[A-Za-z0-9_\-]{10,60}/) != nil }

    /// "90", "90s" or "1h2m3s".
    static func seconds(_ text: String) -> Double {
        if let plain = Double(text) { return max(0, plain) }
        guard let match = text.wholeMatch(of: /(?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s)?/) else { return 0 }
        let numbers = [match.1, match.2, match.3].map { $0.flatMap { Double($0) } ?? 0 }
        return numbers[0] * 3600 + numbers[1] * 60 + numbers[2]
    }

    static func feed(channel id: String) -> URL { URL(string: "https://www.youtube.com/feeds/videos.xml?channel_id=\(id)")! }
    static func feed(playlist id: String) -> URL { URL(string: "https://www.youtube.com/feeds/videos.xml?playlist_id=\(id)")! }
    /// The size without black bars that every video has.
    static func thumbnail(_ id: String) -> URL { URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg")! }
}
