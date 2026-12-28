import Foundation

/// A podcast found in Apple's directory or in a link, before its feed has been read.
struct ShowEntry: Hashable, Identifiable {
    var id: String
    var title: String
    var author = ""
    var artworkURL: URL?
    var feedURL: URL?
}

@MainActor
final class PodcastService {
    private let library: Library
    init(library: Library) { self.library = library }

    private static var country: String { (Locale.current.region?.identifier ?? "SA").lowercased() }

    func search(_ term: String) async throws -> [ShowEntry] {
        var parts = URLComponents(string: "https://itunes.apple.com/search")!
        parts.queryItems = [.init(name: "media", value: "podcast"), .init(name: "limit", value: "30"),
                            .init(name: "country", value: Self.country), .init(name: "term", value: term)]
        return try Self.entries(from: await Web.data(from: parts.url!))
    }

    /// The most followed podcasts in the user's country, or in Saudi Arabia where Apple keeps no list.
    func popular() async throws -> [ShowEntry] {
        for country in [Self.country, "sa"] {
            let address = URL(string: "https://rss.marketingtools.apple.com/api/v2/\(country)/podcasts/top/25/podcasts.json")!
            guard let data = try? await Web.data(from: address), let list = try? JSONDecoder().decode(TopList.self, from: data),
                  !list.feed.results.isEmpty else { continue }
            return list.feed.results.map {
                ShowEntry(id: $0.id, title: $0.name, author: $0.artistName ?? "",
                          artworkURL: $0.artworkUrl100.flatMap { URL(string: $0.replacingOccurrences(of: "100x100", with: "400x400")) })
            }
        }
        throw Failure("تعذّر تحميل قائمة البودكاست الشائعة.")
    }

    func open(_ entry: ShowEntry) async throws -> Show {
        if let url = entry.feedURL { return try await load(url) }
        let address = URL(string: "https://itunes.apple.com/lookup?id=\(entry.id)&country=\(Self.country)")!
        var found = try Self.entries(from: await Web.data(from: address)).first?.feedURL
        if found == nil {
            found = try Self.entries(from: await Web.data(from: URL(string: "https://itunes.apple.com/lookup?id=\(entry.id)")!)).first?.feedURL
        }
        guard let found else { throw Failure("لا ينشر هذا البودكاست حلقاته خارج تطبيق Apple.") }
        return try await load(found)
    }

    func load(_ address: URL) async throws -> Show {
        let data = try await Web.data(from: address, fresh: true)
        guard let show = await Task.detached(operation: { FeedParser.parse(data, address: address) }).value else {
            throw Failure("هذا الرابط ليس خلاصة بودكاست (RSS).")
        }
        return show
    }

    /// Updates followed shows that have not been checked for an hour, or all of them.
    func refresh(all: Bool = false) async {
        let due = library.shows.filter { all || ($0.refreshedAt ?? .distantPast) < .now.addingTimeInterval(-3600) }
        await withTaskGroup(of: Show?.self) { group in
            for show in due {
                guard let address = URL(string: show.id) else { continue }
                group.addTask { try? await self.load(address) }
            }
            for await fresh in group {
                // The user may have stopped following it in the meantime.
                guard let fresh, let known = library.show(fresh.id) else { continue }
                var merged = known.merged(with: fresh)
                if merged.artworkURL == nil { merged.artworkURL = known.artworkURL }
                library.follow(merged)
            }
        }
    }

    private struct TopList: Decodable {
        struct Feed: Decodable { var results: [Entry] }
        struct Entry: Decodable { var id, name: String; var artistName, artworkUrl100: String? }
        var feed: Feed
    }

    private struct SearchResults: Decodable {
        struct Entry: Decodable {
            var collectionId: Int?
            var collectionName, artistName, artworkUrl600, artworkUrl100, feedUrl: String?
        }
        var results: [Entry]
    }

    nonisolated static func entries(from data: Data) throws -> [ShowEntry] {
        try JSONDecoder().decode(SearchResults.self, from: data).results.compactMap { entry in
            guard let title = entry.collectionName, let feed = entry.feedUrl.flatMap({ URL(string: $0) }) else { return nil }
            return ShowEntry(id: entry.collectionId.map { "\($0)" } ?? feed.absoluteString, title: title, author: entry.artistName ?? "",
                             artworkURL: (entry.artworkUrl600 ?? entry.artworkUrl100).flatMap { URL(string: $0) }, feedURL: feed)
        }
    }
}
