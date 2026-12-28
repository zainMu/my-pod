import Foundation
import Testing
@testable import MyPod

struct FeedTests {
    @Test func readsAPodcastFeed() throws {
        let xml = """
        <?xml version="1.0"?><rss xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd" xmlns:content="http://purl.org/rss/1.0/modules/content/"><channel>
        <title>فنجان</title><itunes:author>ثمانية</itunes:author><description><![CDATA[<p>حوارات &amp; قصص</p>]]></description>
        <image><url>https://a.example/small.jpg</url><title>ليس العنوان</title></image><itunes:image href="https://a.example/big.jpg"/>
        <item><title>الحلقة ٢ &amp; أكثر</title><guid>two</guid><pubDate>Tue, 15 Dec 2026 08:30:00 +0300</pubDate>
        <itunes:duration>1:02:03</itunes:duration><enclosure url="http://a.example/2.mp3" type="audio/mpeg"/>
        <description>00:00 المقدمة\n12:30 الموضوع</description></item>
        <item><title>الحلقة ١</title><guid>one</guid><pubDate>Mon, 07 Dec 2026 08:30:00 GMT</pubDate><itunes:duration>600</itunes:duration>
        <enclosure url="https://a.example/1.mp3" type="audio/mpeg"/></item>
        <item><title>خبر بلا صوت</title><guid>news</guid></item></channel></rss>
        """
        let show = try #require(FeedParser.parse(Data(xml.utf8), address: URL(string: "https://a.example/feed")!))
        #expect(show.title == "فنجان")
        #expect(show.author == "ثمانية")
        #expect(show.summary == "حوارات & قصص")
        #expect(show.artworkURL?.lastPathComponent == "big.jpg")
        #expect(show.kind == .podcast)
        #expect(show.episodes.map(\.id) == ["two", "one"])
        #expect(show.episodes[0].title == "الحلقة ٢ & أكثر")
        #expect(show.episodes[0].duration == 3723)
        #expect(show.episodes[0].publishedAt == Date(timeIntervalSince1970: 1_797_312_600))
        let item = try #require(show.item(for: show.episodes[0]))
        #expect(item.chapters.map(\.start) == [0, 750])
        #expect(item.speedKey == "https://a.example/feed")
    }

    @Test func readsAYouTubeFeed() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?><feed xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns:media="http://search.yahoo.com/mrss/" xmlns="http://www.w3.org/2005/Atom">
        <id>yt:channel:x</id><title>TED</title><author><name>TED</name></author><published>2006-12-06T23:27:08+00:00</published>
        <entry><id>yt:video:1mWK9tYXtUE</id><yt:videoId>1mWK9tYXtUE</yt:videoId><title>A talk</title><author><name>TED</name></author>
        <published>2026-12-28T18:00:17+00:00</published><media:group><media:title>A talk</media:title>
        <media:thumbnail url="https://i2.ytimg.com/vi/1mWK9tYXtUE/hqdefault.jpg"/><media:description>About it</media:description></media:group></entry></feed>
        """
        let show = try #require(FeedParser.parse(Data(xml.utf8), address: YouTubeLink.feed(channel: "UCAuUUnT6oDeKwE6v1NGQxug")))
        #expect(show.kind == .youtube)
        #expect(show.title == "TED")
        #expect(show.episodes.first?.videoID == "1mWK9tYXtUE")
        #expect(show.episodes.first?.publishedAt != nil)
        let item = try #require(show.item(for: show.episodes[0]))
        #expect(item.isYouTube && item.id == "yt:1mWK9tYXtUE")
    }

    @Test func rejectsAWebPage() {
        #expect(FeedParser.parse(Data("<html><head><title>x</title></head></html>".utf8), address: URL(string: "https://a.example")!) == nil)
    }

    @Test func keepsOlderEpisodesOnRefresh() {
        func episode(_ id: String, _ day: Double) -> Episode { Episode(id: id, title: id, publishedAt: Date(timeIntervalSince1970: day * 86400)) }
        let old = Show(id: "f", kind: .youtube, title: "t", episodes: [episode("b", 2), episode("a", 1)])
        let new = Show(id: "f", kind: .youtube, title: "t2", episodes: [episode("c", 3), episode("b", 2)])
        #expect(old.merged(with: new).episodes.map(\.id) == ["c", "b", "a"])
        #expect(old.merged(with: new).title == "t2")
    }
}

struct LinkTests {
    @Test(arguments: [
        ("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=1m5s", YouTubeLink.video(id: "dQw4w9WgXcQ", start: 65)),
        ("https://youtu.be/dQw4w9WgXcQ?si=abc&t=90", .video(id: "dQw4w9WgXcQ", start: 90)),
        ("m.youtube.com/watch?v=dQw4w9WgXcQ", .video(id: "dQw4w9WgXcQ", start: 0)),
        ("شاهد هذا\nhttps://youtube.com/shorts/dQw4w9WgXcQ?feature=share", .video(id: "dQw4w9WgXcQ", start: 0)),
        ("https://www.youtube.com/live/dQw4w9WgXcQ", .video(id: "dQw4w9WgXcQ", start: 0)),
        ("https://youtube.com/playlist?list=PLabcdefghij123", .playlist(id: "PLabcdefghij123")),
        ("https://www.youtube.com/channel/UCAuUUnT6oDeKwE6v1NGQxug", .channel(id: "UCAuUUnT6oDeKwE6v1NGQxug")),
        ("https://www.youtube.com/@TED/videos", .handle("@TED")),
        ("@TED", .handle("@TED")),
    ])
    func understands(_ text: String, _ link: YouTubeLink) { #expect(YouTubeLink.parse(text) == link) }

    @Test(arguments: ["", "فنجان", "https://example.com/watch?v=dQw4w9WgXcQ", "https://notyoutube.com/watch?v=dQw4w9WgXcQ", "https://youtube.com/", "https://youtu.be/short"])
    func refuses(_ text: String) { #expect(YouTubeLink.parse(text) == nil) }

    @Test func readsAChannelPage() {
        let html = #"<link rel="canonical" href="https://www.youtube.com/channel/UCAuUUnT6oDeKwE6v1NGQxug"><meta property="og:image" content="https://yt3.example/pic=s900">"#
        let page = YouTubeService.readChannelPage(html)
        #expect(page.id == "UCAuUUnT6oDeKwE6v1NGQxug")
        #expect(page.picture?.host() == "yt3.example")
    }
}

struct TextTests {
    @Test func times() {
        #expect(Format.clock(0) == "0:00")
        #expect(Format.clock(65.9) == "1:05")
        #expect(Format.clock(3723) == "1:02:03")
        #expect(Format.clock(.nan) == "0:00")
        #expect(Format.speed(1) == "1×")
        #expect(Format.speed(1.5) == "1.5×")
        #expect(Format.speed(1.25) == "1.25×")
    }

    @Test func arabicCounting() {
        #expect(Format.minutes(1) == "دقيقة واحدة")
        #expect(Format.minutes(2) == "دقيقتان")
        #expect(Format.minutes(5) == "5 دقائق")
        #expect(Format.minutes(30) == "30 دقيقة")
        #expect(Format.files(1) == "ملف واحد")
        #expect(Format.length(5400) == "ساعة واحدة و30 دقيقة")
    }

    @Test func repairsOldArabicTags() {
        #expect(ArabicText.repair("ãÍÇÖÑÉ") == "محاضرة")
        #expect(ArabicText.repair("محاضرة") == "محاضرة")
        #expect(ArabicText.repair("Beyoncé - Déjà Vu") == "Beyoncé - Déjà Vu")
    }

    @Test func chaptersFromADescription() {
        #expect(DescriptionChapters.find(in: "0:00 Intro\n(05:10) - First\n1:02:00 | Last").map(\.start) == [0, 310, 3720])
        #expect(DescriptionChapters.find(in: "0:00 Intro\n(05:10) - First")[1].title == "First")
        #expect(DescriptionChapters.find(in: "نلتقي 9:30 مساء\nو 8:15 صباحا").isEmpty)
        #expect(DescriptionChapters.find(in: "9:30 مساء\n8:15 صباحا").isEmpty)
    }
}
