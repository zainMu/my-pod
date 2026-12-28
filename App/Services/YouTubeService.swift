import Foundation

@MainActor
final class YouTubeService {
    private let podcasts: PodcastService
    init(podcasts: PodcastService) { self.podcasts = podcasts }

    /// Asks YouTube for the title and channel of a video.
    func video(_ id: String) async throws -> MediaItem {
        struct Details: Decodable { var title: String; var author_name: String? }
        var parts = URLComponents(string: "https://www.youtube.com/oembed")!
        parts.queryItems = [.init(name: "format", value: "json"), .init(name: "url", value: "https://www.youtube.com/watch?v=\(id)")]
        guard let details = try? JSONDecoder().decode(Details.self, from: await Web.data(from: parts.url!)) else {
            throw Failure("تعذّر فتح هذا الفيديو. قد يكون خاصًا أو محذوفًا، أو لا يُسمح بتشغيله خارج YouTube.")
        }
        return MediaItem(id: MediaItem.videoItemID(id), title: details.title, author: details.author_name ?? "YouTube",
                         source: .youtube(videoID: id), artwork: .remote(YouTubeLink.thumbnail(id)))
    }

    /// The videos of a channel or playlist, from the public feed YouTube keeps for it.
    func show(_ link: YouTubeLink) async throws -> Show {
        switch link {
        case .channel(let id): return try await channel(id)
        case .playlist(let id):
            var show = try await podcasts.load(YouTubeLink.feed(playlist: id))
            show.artworkURL = show.episodes.first?.artworkURL
            return show
        case .handle(let name):
            let page = try await channelPage("https://www.youtube.com/" + (name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name))
            guard let id = page.id else { throw Failure("لم أجد قناة بهذا الاسم.") }
            return try await channel(id, picture: page.picture)
        case .video: throw Failure("هذا رابط فيديو وليس قناة.")
        }
    }

    private func channel(_ id: String, picture: URL? = nil) async throws -> Show {
        var show = try await podcasts.load(YouTubeLink.feed(channel: id))
        if let picture { show.artworkURL = picture }
        else { show.artworkURL = (try? await channelPage("https://www.youtube.com/channel/\(id)"))?.picture ?? show.episodes.first?.artworkURL }
        return show
    }

    private func channelPage(_ address: String) async throws -> (id: String?, picture: URL?) {
        guard let url = URL(string: address) else { throw Failure("هذا الرابط غير صحيح.") }
        let html = String(decoding: try await Web.data(from: url, asPhone: true), as: UTF8.self)
        return Self.readChannelPage(html)
    }

    nonisolated static func readChannelPage(_ html: String) -> (id: String?, picture: URL?) {
        let id = html.firstMatch(of: /youtube\.com\/channel\/(UC[\w\-]{22})/).map { String($0.1) }
        let picture = html.firstMatch(of: /<meta property="og:image" content="(https:[^"]+)"/).flatMap { URL(string: String($0.1)) }
        return (id, picture)
    }
}
