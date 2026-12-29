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

    /// For a folder or a playlist: the first picture in it, else one drawn from its name.
    init(of items: [MediaItem], named name: String, corner: CGFloat = 12) {
        artwork = items.lazy.compactMap(\.artwork).first
        seed = name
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
    @Environment(\.editMode) private var editMode

    var body: some View {
        // While files are being chosen, a tap has to reach the list.
        if editMode?.wrappedValue.isEditing == true { face } else {
            HStack(spacing: 12) {
                Button(action: play) { face }.buttonStyle(.plain)
                Menu { ItemActions(items: [item]) } label: {
                    Image(systemName: "ellipsis").frame(width: 36, height: 44).contentShape(.rect)
                }
                .foregroundStyle(.secondary)
                .accessibilityLabel("خيارات \(item.title)")
            }
        }
    }

    private var face: some View {
        HStack(spacing: 12) {
            Cover(item, corner: 10).frame(width: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.body.weight(.medium)).lineLimit(2)
                    .foregroundStyle(item.isFinished ? .secondary : .primary)
                HStack(spacing: 5) {
                    if player.currentID == item.id { PlayingMark(isPlaying: player.isPlaying) }
                    if item.isFinished { Image(systemName: "checkmark.circle.fill").accessibilityLabel("مكتمل") }
                    Text(details).lineLimit(1)
                }
                .font(.footnote).foregroundStyle(.secondary)
                if item.isStarted, item.duration > 0 { ProgressLine(value: item.progress).frame(maxWidth: 140) }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }

    private var details: String {
        var parts: [String] = []
        if showsAuthor, !item.author.isEmpty { parts.append(item.author) }
        if item.isStarted, item.duration > 0 { parts.append("بقي \(Format.length(item.duration - item.position))") }
        else if item.duration > 0 { parts.append(item.mode == .music ? Format.clock(item.duration) : Format.length(item.duration)) }
        return parts.joined(separator: " · ")
    }
}

/// What can be done with one file or several, the same everywhere.
struct ItemActions: View {
    let items: [MediaItem]
    /// The bar under chosen files has its own buttons for playlists, folders and deleting.
    var isInBar = false
    var done: () -> Void = {}
    @Environment(AppModel.self) private var model
    @Environment(Player.self) private var player
    @Environment(Library.self) private var library

    var body: some View {
        Button("تشغيل بعد الحالي", systemImage: "text.line.first.and.arrowtriangle.forward") { player.playNext(items); done() }
        Button("إضافة إلى الانتظار", systemImage: "text.append") { player.addToQueue(items); done() }
        if !isInBar {
            PlaylistMenu(items: items)
            Menu("نقل إلى مجلد", systemImage: "folder") { FolderChoices(items: items) }
        }
        Divider()
        if items.count == 1 {
            Button("تغيير الاسم", systemImage: "pencil") { model.askForName(.file(items[0]), then: done) }
        }
        let podcasts = items.filter { $0.mode == .podcast }
        if !podcasts.isEmpty {
            let areHeard = podcasts.allSatisfy(\.isFinished)
            Button(areHeard ? "وضع علامة غير مسموع" : "وضع علامة مسموع", systemImage: areHeard ? "circle" : "checkmark.circle") {
                podcasts.forEach { library.update($0.id) { $0.isFinished = !areHeard; $0.position = 0 } }
                done()
            }
        }
        ForEach(ListenMode.allCases.filter { mode in items.contains { $0.mode != mode } }, id: \.self) { mode in
            Button("نقل إلى \(mode.name)", systemImage: mode == .music ? "music.note" : "mic") {
                items.forEach { library.update($0.id) { $0.mode = mode } }
                done()
            }
        }
        ShareLink("مشاركة", items: items.map(\.url))
        if !isInBar {
            Divider()
            Button("حذف الملف", systemImage: "trash", role: .destructive) { model.delete(items) }
        }
    }
}

/// A folder or a playlist, as one line.
struct GroupRow: View {
    let name: String
    let items: [MediaItem]

    var body: some View {
        HStack(spacing: 12) {
            Cover(of: items, named: name, corner: 10).frame(width: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.body.weight(.medium)).lineLimit(2)
                Text(details).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        if items.isEmpty { return "فارغة" }
        let heard = items.filter(\.isFinished).count
        let length = Format.length(items.reduce(0) { $0 + $1.duration })
        return [Format.files(items.count), heard > 0 ? "سمعت \(heard)" : length].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// The top of the page of a folder or a playlist. `items` must not be empty.
struct GroupHeader: View {
    let name: String
    var author = ""
    let items: [MediaItem]
    let play: (MediaItem) -> Void
    @Environment(Player.self) private var player

    var body: some View {
        VStack(spacing: 14) {
            Cover(of: items, named: name, corner: 24).frame(width: 180)
            if !author.isEmpty { Text(author).font(.subheadline).foregroundStyle(.secondary) }
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    Button { play(next) } label: { label(items.contains(where: \.isStarted) ? "أكمل" : "تشغيل", "play.fill") }
                        .buttonStyle(.glassProminent)
                        .accessibilityIdentifier("playAll")
                    if items.allSatisfy({ $0.mode == .music }) {
                        Button {
                            player.setShuffled(true)
                            items.randomElement().map(play)
                        } label: { label("عشوائي", "shuffle") }
                        .buttonStyle(.glass)
                    }
                }
                .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity).listRowBackground(Color.clear).listRowSeparator(.hidden)
    }

    private func label(_ text: String, _ symbol: String) -> some View {
        HStack(spacing: 8) { Image(systemName: symbol); Text(text) }.fontWeight(.semibold).frame(maxWidth: .infinity)
    }

    /// The one being listened to, else the first unheard, else the first.
    private var next: MediaItem {
        items.filter(\.isStarted).max { ($0.lastPlayedAt ?? .distantPast) < ($1.lastPlayedAt ?? .distantPast) }
            ?? items.first { !$0.isFinished } ?? items[0]
    }
}
