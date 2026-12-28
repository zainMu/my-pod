import Foundation

/// Reads podcast feeds (RSS) and the feeds of YouTube channels and playlists (Atom).
final class FeedParser: NSObject, XMLParserDelegate {
    static func parse(_ data: Data, address: URL) -> Show? {
        let reader = FeedParser()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        // A broken line near the end should not lose the episodes before it.
        _ = parser.parse()
        guard reader.sawFeed, !reader.show.title.isEmpty else { return nil }
        var show = reader.show
        show = Show(id: address.absoluteString, kind: show.kind, title: show.title, author: show.author,
                    summary: PlainText.from(html: show.summary, limit: 1500), artworkURL: show.artworkURL,
                    episodes: show.episodes, refreshedAt: .now)
        return show
    }

    private var show = Show(id: "", kind: .podcast, title: "")
    private var sawFeed = false
    private var path: [String] = []
    private var text = ""
    private var entry: Entry?

    private struct Entry {
        var guid = "", title = "", summary = "", details = "", link = ""
        var date: Date?
        var duration = 0.0
        var audio: URL?
        var videoID: String?
        var artwork: URL?
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        path.append(name)
        text = ""
        switch name {
        case "rss", "feed":
            sawFeed = true
            if attributes["xmlns:yt"] != nil { show.kind = .youtube }
        case "item", "entry": entry = Entry()
        case "enclosure":
            let type = attributes["type"] ?? ""
            guard entry != nil, entry?.audio == nil, type.isEmpty || type.hasPrefix("audio") || type.hasPrefix("video") || type.contains("octet") else { return }
            entry?.audio = Self.url(attributes["url"])
        case "itunes:image":
            let url = Self.url(attributes["href"])
            if entry != nil { entry?.artwork = url } else if let url { show.artworkURL = url }
        case "media:thumbnail":
            if entry != nil, entry?.artwork == nil { entry?.artwork = Self.url(attributes["url"]) }
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, foundCDATA block: Data) { text += String(decoding: block, as: UTF8.self) }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parent = path.dropLast().last ?? ""
        path.removeLast()
        text = ""
        if entry != nil { readEntry(name, value, parent) } else { readShow(name, value, parent) }
    }

    private func readShow(_ name: String, _ value: String, _ parent: String) {
        guard !value.isEmpty else { return }
        switch (parent, name) {
        case ("channel", "title"), ("feed", "title"): show.title = PlainText.from(html: value, limit: 300)
        case ("channel", "itunes:author"), ("author", "name"): show.author = PlainText.from(html: value, limit: 200)
        case ("channel", "description"), ("feed", "subtitle"): show.summary = value
        case ("channel", "itunes:summary"): if show.summary.isEmpty { show.summary = value }
        case ("image", "url"): if show.artworkURL == nil { show.artworkURL = Self.url(value) }
        default: break
        }
    }

    private func readEntry(_ name: String, _ value: String, _ parent: String) {
        switch name {
        case "title": if parent == "item" || parent == "entry" { entry?.title = PlainText.from(html: value, limit: 300) }
        case "guid", "id": if entry?.guid.isEmpty == true { entry?.guid = value }
        case "yt:videoId": entry?.videoID = value
        case "pubDate", "published": entry?.date = FeedDate.parse(value)
        case "itunes:duration": entry?.duration = Self.duration(value)
        case "description", "itunes:summary", "media:description": if value.count > (entry?.summary.count ?? 0) { entry?.summary = value }
        case "content:encoded": entry?.details = value
        case "item", "entry":
            finishEntry()
        default: break
        }
    }

    private func finishEntry() {
        guard let done = entry else { return }
        entry = nil
        guard done.audio != nil || done.videoID != nil, !done.title.isEmpty else { return }
        let id = done.videoID ?? (done.guid.isEmpty ? done.audio?.absoluteString ?? done.title : done.guid)
        guard !show.episodes.contains(where: { $0.id == id }) else { return }
        let body = done.summary.count >= done.details.count ? done.summary : done.details
        show.episodes.append(Episode(
            id: id, title: done.title, summary: PlainText.from(html: body, limit: 4000), publishedAt: done.date,
            duration: done.duration, audioURL: done.audio, videoID: done.videoID,
            artworkURL: done.videoID.map(YouTubeLink.thumbnail) ?? done.artwork))
    }

    private static func url(_ text: String?) -> URL? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        guard let url = URL(string: text), url.scheme == "http" || url.scheme == "https" else { return nil }
        return url
    }

    /// "3600", "60:00" or "1:00:00".
    static func duration(_ text: String) -> Double {
        let parts = text.split(separator: ":").map { Double($0) }
        guard !parts.isEmpty, parts.count <= 3, !parts.contains(nil) else { return 0 }
        return parts.reduce(0) { $0 * 60 + ($1 ?? 0) }
    }
}

enum FeedDate {
    private static let formatters: [DateFormatter] = [
        "EEE, d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm:ss zzz", "EEE, d MMM yyyy HH:mm Z",
        "d MMM yyyy HH:mm:ss Z", "yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd'T'HH:mm:ss.SSSZ", "yyyy-MM-dd",
    ].map {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = $0
        return formatter
    }

    static func parse(_ text: String) -> Date? {
        for formatter in formatters { if let date = formatter.date(from: text) { return date } }
        return nil
    }
}

enum PlainText {
    static func from(html: String, limit: Int) -> String {
        var text = html
        if text.contains("<") {
            text = text.replacing(/<br\s*\/?>|<\/(p|div|li|h\d)>/.ignoresCase(), with: "\n")
            text = text.replacing(/<[^>]{1,2000}>/, with: "")
        }
        if text.contains("&") {
            for (entity, plain) in [("&nbsp;", " "), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">"),
                                    ("&rsquo;", "’"), ("&lsquo;", "‘"), ("&ldquo;", "“"), ("&rdquo;", "”"), ("&ndash;", "–"), ("&mdash;", "—"), ("&hellip;", "…")] {
                text = text.replacingOccurrences(of: entity, with: plain)
            }
            text = text.replacing(/&#(x?)([0-9a-fA-F]{1,6});/) { match in
                UInt32(match.2, radix: match.1.isEmpty ? 10 : 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? ""
            }
            // Last, so that "&amp;lt;" becomes "&lt;" and not "<".
            text = text.replacingOccurrences(of: "&amp;", with: "&")
        }
        text = text.replacing(/[ \t]+\n/, with: "\n").replacing(/\n{3,}/, with: "\n\n")
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.count > limit ? String(text.prefix(limit)) + "…" : text
    }
}
