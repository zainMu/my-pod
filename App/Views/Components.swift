import SwiftUI

/// The cover for something without a picture: its colors and bars come from its name.
struct DrawnCover: View {
    let seed: String

    var body: some View {
        let colors = Palette(seed: seed).colors
        let heights = Self.heights(seed)
        GeometryReader { box in
            let side = box.size.width
            ZStack {
                LinearGradient(colors: [colors[0], colors[1], colors[2]], startPoint: .topLeading, endPoint: .bottomTrailing)
                HStack(spacing: side * 0.045) {
                    ForEach(heights.indices, id: \.self) { index in
                        Capsule().fill(.white.opacity(0.88)).frame(width: side * 0.062, height: side * heights[index])
                    }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private static func heights(_ seed: String) -> [CGFloat] {
        var number = seed.unicodeScalars.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1.value)) &* 1099511628211 }
        return (0..<5).map { index in
            number = number &* 6364136223846793005 &+ 1442695040888963407
            let middle = 1 - abs(CGFloat(index) - 2) * 0.16
            return (0.16 + CGFloat(number >> 40 % 100) / 100 * 0.34) * middle
        }
    }
}

struct Cover: View {
    let artwork: Artwork?
    let seed: String
    var corner: CGFloat = 12
    @State private var image: UIImage?

    init(_ item: MediaItem, corner: CGFloat = 12) {
        artwork = item.artwork
        seed = item.collection.isEmpty ? item.title : item.collection
        self.corner = corner
    }

    init(url: URL?, seed: String, corner: CGFloat = 12) {
        artwork = url.map(Artwork.remote)
        self.seed = seed
        self.corner = corner
    }

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image = image ?? ArtworkStore.shared.cached(artwork) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    DrawnCover(seed: seed)
                }
            }
            .clipShape(.rect(cornerRadius: corner, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.5) }
            .task(id: artwork) {
                image = nil
                if let artwork { image = await ArtworkStore.shared.image(artwork) }
            }
            .accessibilityHidden(true)
    }
}

/// Soft color from a cover, for the glass to pick up.
struct AmbientBackground: View {
    var palette: Palette?
    var strength = 0.5

    var body: some View {
        let colors = palette?.colors ?? [.accentColor, .orange, .brown]
        ZStack(alignment: .top) {
            Color(.systemBackground)
            LinearGradient(colors: [colors[0].opacity(strength), colors[1].opacity(strength * 0.45), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 420)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.8), value: palette)
    }
}

extension View {
    /// The background of the main pages follows what is playing.
    func ambientPage() -> some View { modifier(AmbientPage()) }
}

private struct AmbientPage: ViewModifier {
    @Environment(Player.self) private var player
    @State private var palette: Palette?

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background { AmbientBackground(palette: palette, strength: 0.34) }
            .task(id: player.currentID) {
                guard let item = player.item else { palette = nil; return }
                palette = await ArtworkStore.shared.palette(for: item)
            }
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.title3.bold()).frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

struct ProgressLine: View {
    let value: Double
    var body: some View {
        Capsule().fill(.primary.opacity(0.14)).frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { box in Capsule().fill(.tint).frame(width: max(4, box.size.width * value)) }
            }
            .accessibilityHidden(true)
    }
}

/// Bars that move while the item plays.
struct PlayingMark: View {
    let isPlaying: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Image(systemName: "waveform")
            .symbolEffect(.variableColor.iterative, options: .repeating, isActive: isPlaying && !reduceMotion && !Self.isStill)
            .foregroundStyle(.tint)
            .accessibilityLabel(isPlaying ? "يعمل الآن" : "متوقف مؤقتًا")
    }

    #if DEBUG
    /// Screen tests wait for every animation to end before each tap, and this one never does.
    private static let isStill = ProcessInfo.processInfo.arguments.contains("-demo")
    #else
    private static let isStill = false
    #endif
}

/// One line for anything playable.
struct ItemRow: View {
    let item: MediaItem
    var showsAuthor = true
    let play: () -> Void
    @Environment(Player.self) private var player
    @Environment(Downloader.self) private var downloads

    var body: some View {
        HStack(spacing: 12) {
            Button(action: play) {
                HStack(spacing: 12) {
                    Cover(item, corner: 10).frame(width: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title).font(.body.weight(.medium)).lineLimit(2)
                            .foregroundStyle(item.isFinished ? .secondary : .primary)
                        HStack(spacing: 5) {
                            if player.currentID == item.id { PlayingMark(isPlaying: player.isPlaying) }
                            if item.isFinished { Image(systemName: "checkmark.circle.fill").accessibilityLabel("مكتمل") }
                            if item.download != nil { Image(systemName: "arrow.down.circle.fill").accessibilityLabel("محمّل") }
                            Text(details).lineLimit(1)
                        }
                        .font(.footnote).foregroundStyle(.secondary)
                        if item.isStarted, item.duration > 0 { ProgressLine(value: item.progress).frame(maxWidth: 140) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if let share = downloads.progress[item.id] {
                Button { downloads.cancel(item.id) } label: {
                    ZStack {
                        Circle().stroke(.primary.opacity(0.14), lineWidth: 3)
                        Circle().trim(from: 0, to: max(0.03, share)).stroke(.tint, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                        Image(systemName: "stop.fill").font(.system(size: 9)).foregroundStyle(.tint)
                    }
                    .frame(width: 26, height: 26).frame(width: 36, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel("إلغاء التنزيل")
            }
            Menu { ItemActions(item: item) } label: {
                Image(systemName: "ellipsis").frame(width: 36, height: 44).contentShape(.rect)
            }
            .foregroundStyle(.secondary)
            .accessibilityLabel("خيارات \(item.title)")
        }
    }

    private var details: String {
        var parts: [String] = []
        if let date = item.publishedAt { parts.append(Format.day(date)) }
        else if showsAuthor, !item.author.isEmpty { parts.append(item.author) }
        if item.isStarted, item.duration > 0 { parts.append("بقي \(Format.length(item.duration - item.position))") }
        else if item.duration > 0 { parts.append(item.mode == .music ? Format.clock(item.duration) : Format.length(item.duration)) }
        return parts.joined(separator: " · ")
    }
}

/// The menu of an item, the same everywhere.
struct ItemActions: View {
    let item: MediaItem
    @Environment(AppModel.self) private var model
    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @Environment(Downloader.self) private var downloads

    var body: some View {
        Button("تشغيل بعد الحالي", systemImage: "text.line.first.and.arrowtriangle.forward") { player.playNext(item) }
        Button("إضافة إلى الانتظار", systemImage: "text.append") { player.addToQueue(item) }
        Divider()
        if item.mode == .podcast {
            Button(item.isFinished ? "وضع علامة غير مسموع" : "وضع علامة مسموع", systemImage: item.isFinished ? "circle" : "checkmark.circle") {
                if library.items[item.id] == nil { library.put(item) }
                library.update(item.id) { $0.isFinished.toggle(); $0.position = 0 }
            }
        }
        if case .stream = item.source {
            if item.download != nil {
                Button("حذف التنزيل", systemImage: "arrow.down.circle.badge.xmark") { downloads.remove(item) }
            } else if downloads.progress[item.id] == nil {
                Button("تنزيل", systemImage: "arrow.down.circle") { downloads.start(item) }
            }
        }
        if item.isFile {
            let other: ListenMode = item.mode == .podcast ? .music : .podcast
            Button("نقل إلى \(other.name)", systemImage: other == .music ? "music.note" : "mic") { library.update(item.id) { $0.mode = other } }
        }
        if let id = item.videoID, let url = URL(string: "https://youtu.be/\(id)") { ShareLink("مشاركة", item: url) }
        if item.isFile, let url = item.audioURL { ShareLink("مشاركة", item: url) }
        if item.isFile || (item.isYouTube && item.showID == nil) {
            Divider()
            Button(item.isFile ? "حذف الملف" : "إزالة من القائمة", systemImage: "trash", role: .destructive) { model.delete(item) }
        }
    }
}

struct ShowTile: View {
    let title: String
    let author: String
    let artworkURL: URL?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Cover(url: artworkURL, seed: title, corner: 18)
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text(author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .multilineTextAlignment(.leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
