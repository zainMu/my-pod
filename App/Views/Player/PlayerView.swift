import AVKit
import SwiftUI

struct PlayerView: View {
    enum Panel: String, Identifiable { case speed, sleep, lists; var id: String { rawValue } }

    @Environment(AppModel.self) private var model
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var panel: Panel?
    @State private var palette: Palette?
    @State private var bookmarks = 0
    @State private var dimmer = ScreenDimmer()

    var body: some View {
        ZStack {
            PlayerBackground(palette: palette, moves: player.isPlaying)
            if let item = player.item {
                VStack(spacing: 0) {
                    topBar(item)
                    Spacer(minLength: 12)
                    picture(item)
                    Spacer(minLength: 16)
                    titles(item)
                    if let problem = player.problem { problemBar(problem) }
                    Scrubber().padding(.top, 14)
                    transport(item).padding(.vertical, 14)
                    Spacer(minLength: 8)
                    tools(item)
                }
                .padding(.horizontal, 24).padding(.bottom, 10)
                .frame(maxWidth: 520)
            }
        }
        .environment(\.colorScheme, .dark)
        .environment(\.layoutDirection, .rightToLeft)
        .tint(.white)
        .sheet(item: $panel) { panel in
            Group {
                switch panel {
                case .speed: SpeedPanel()
                case .sleep: SleepPanel()
                case .lists: ListsPanel()
                }
            }
            .environment(\.layoutDirection, .rightToLeft)
            .preferredColorScheme(.dark)
            .tint(.orange)
        }
        .task(id: player.currentID) {
            guard let item = player.item else { dismiss(); return }
            palette = await ArtworkStore.shared.palette(for: item)
        }
        .onChange(of: player.isPlaying) { if !player.isPlaying { dimmer.restore() } }
        .onDisappear { dimmer.restore() }
        .sensoryFeedback(.success, trigger: bookmarks)
    }

    private func topBar(_ item: MediaItem) -> some View {
        HStack {
            Button("إغلاق المشغّل", systemImage: "chevron.down") { dismiss() }
                .accessibilityIdentifier("closePlayer")
            Spacer()
            if !item.collection.isEmpty { Text(item.collection).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1) }
            Spacer()
            Menu("خيارات", systemImage: "ellipsis") { ItemActions(item: item) }
        }
        .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)
        .padding(.top, 6)
    }

    @ViewBuilder private func picture(_ item: MediaItem) -> some View {
        if item.isYouTube {
            VStack(spacing: 14) {
                // Nothing may cover the video or its controls.
                VideoFrame(engine: model.videoEngine).aspectRatio(16 / 9, contentMode: .fit).frame(minHeight: 200)
                    .clipShape(.rect(cornerRadius: 18, style: .continuous))
                    .padding(.horizontal, -12)
                Button(dimmer.isDimmed ? "إعادة السطوع" : "تعتيم الشاشة", systemImage: dimmer.isDimmed ? "sun.max.fill" : "moon.fill") { dimmer.toggle() }
                    .buttonStyle(.glass)
            }
        } else {
            Cover(item, corner: 32)
                .shadow(color: .black.opacity(0.35), radius: 30, y: 16)
                .scaleEffect(player.isPlaying ? 1 : 0.86)
                .animation(.spring(duration: 0.5, bounce: 0.25), value: player.isPlaying)
                .layoutPriority(-1)
        }
    }

    private func titles(_ item: MediaItem) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.title3.bold()).lineLimit(2)
                Text(player.chapter?.title ?? item.author).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    .contentTransition(.opacity)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if item.mode == .podcast {
                Button("إضافة علامة هنا", systemImage: "bookmark") { player.addBookmark(); bookmarks += 1 }
                    .symbolEffect(.bounce, value: bookmarks)
                    .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)
            }
        }
        .foregroundStyle(.white)
    }

    private func problemBar(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.white)
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular.tint(.red.opacity(0.4)), in: .rect(cornerRadius: 16)).padding(.top, 10)
    }

    /// Transport controls point along the recording, so they stay left to right in Arabic too.
    private func transport(_ item: MediaItem) -> some View {
        GlassEffectContainer(spacing: 18) {
            HStack(spacing: 18) {
                if item.mode == .music {
                    sideButton("السابق", "backward.fill", 60) { player.previous() }
                } else {
                    sideButton("رجوع \(player.settings.skipBack) ثانية", Skip.symbol(forward: false, player.settings.skipBack), 64) { player.skipBack() }
                }
                Button { player.toggle() } label: {
                    ZStack {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 36)).contentTransition(.symbolEffect(.replace))
                            .opacity(player.isBuffering && player.isPlaying ? 0 : 1)
                        if player.isBuffering, player.isPlaying { ProgressView().controlSize(.large) }
                    }
                    .frame(width: 88, height: 88).contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(.white.opacity(0.18)).interactive(), in: .circle)
                .accessibilityLabel(player.isPlaying ? "إيقاف مؤقت" : "تشغيل")
                .accessibilityIdentifier("playPause")
                if item.mode == .music {
                    sideButton("التالي", "forward.fill", 60) { player.next() }
                } else {
                    sideButton("تقديم \(player.settings.skipForward) ثانية", Skip.symbol(forward: true, player.settings.skipForward), 64) { player.skipForward() }
                }
            }
            .foregroundStyle(.white)
        }
        .environment(\.layoutDirection, .leftToRight)
        .sensoryFeedback(.impact(weight: .medium), trigger: player.isPlaying)
    }

    private func sideButton(_ label: String, _ symbol: String, _ side: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 26, weight: .medium)).frame(width: side, height: side).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(label)
    }

    private func tools(_ item: MediaItem) -> some View {
        HStack(spacing: 0) {
            tool("السرعة", id: "speed") { panel = .speed } icon: { Text(Format.speed(player.speed)).font(.callout.weight(.bold)).monospacedDigit() }
            tool("مؤقت النوم", id: "sleep") { panel = .sleep } icon: {
                if player.sleep.mode == .countdown {
                    Text(Format.clock(player.sleep.remaining)).font(.callout.weight(.bold)).monospacedDigit().foregroundStyle(.orange)
                } else { Image(systemName: player.sleep.isActive ? "moon.zzz.fill" : "moon.zzz").foregroundStyle(player.sleep.isActive ? .orange : .white) }
            }
            if item.mode == .music {
                tool("عشوائي", id: "shuffle") { player.setShuffled(!player.isShuffled) } icon: {
                    Image(systemName: "shuffle").foregroundStyle(player.isShuffled ? .orange : .white)
                }
                tool("تكرار", id: "repeat") { cycleRepeat() } icon: {
                    Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat").foregroundStyle(player.repeatMode == .off ? .white : .orange)
                }
            }
            RoutePicker().frame(maxWidth: .infinity, minHeight: 52).accessibilityLabel("جهاز الإخراج")
            tool("القوائم", id: "lists") { panel = .lists } icon: { Image(systemName: "list.bullet") }
        }
        .font(.title3).foregroundStyle(.white)
        .padding(.horizontal, 8)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private func tool(_ label: String, id: String, action: @escaping () -> Void, @ViewBuilder icon: () -> some View) -> some View {
        Button(action: action) { icon().frame(maxWidth: .infinity, minHeight: 52).contentShape(.rect) }
            .buttonStyle(.plain).accessibilityLabel(label).accessibilityIdentifier(id)
    }

    private func cycleRepeat() {
        let modes = Player.RepeatMode.allCases
        player.repeatMode = modes[(modes.firstIndex(of: player.repeatMode)! + 1) % modes.count]
    }
}

/// Slowly drifting color made from the cover.
private struct PlayerBackground: View {
    let palette: Palette?
    let moves: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let colors = palette?.colors ?? [.gray, .brown, .black]
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !moves || reduceMotion)) { time in
            MeshGradient(width: 3, height: 3, points: Self.points(at: time.date), colors: [
                colors[1], colors[0], colors[2],
                colors[0], colors[1], colors[0],
                colors[2], colors[2], colors[1],
            ])
        }
        // Dark enough for white text over any cover.
        .overlay { LinearGradient(colors: [.black.opacity(0.28), .black.opacity(0.6)], startPoint: .top, endPoint: .bottom) }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.8), value: palette)
    }

    private static func points(at date: Date) -> [SIMD2<Float>] {
        let time = Float(date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000))
        func drift(_ middle: Float, _ reach: Float, _ pace: Float) -> Float { middle + reach * sin(time * pace) }
        return [
            SIMD2(0, 0), SIMD2(drift(0.5, 0.15, 0.17), 0), SIMD2(1, 0),
            SIMD2(0, drift(0.45, 0.12, 0.21)), SIMD2(drift(0.5, 0.22, 0.23), drift(0.45, 0.18, 0.19)), SIMD2(1, drift(0.5, 0.12, 0.16)),
            SIMD2(0, 1), SIMD2(0.5, 1), SIMD2(1, 1),
        ]
    }
}

/// The position bar, with a gap at every chapter.
private struct Scrubber: View {
    @Environment(Player.self) private var player
    @State private var dragged: Double?

    var body: some View {
        let position = dragged ?? player.position
        let length = max(player.duration, 1)
        VStack(spacing: 8) {
            GeometryReader { box in
                let width = box.size.width
                ZStack(alignment: .leading) {
                    Rectangle().fill(.white.opacity(0.25))
                    Rectangle().fill(.white).frame(width: width * min(1, position / length))
                    ForEach((player.item?.chapters ?? []).filter { $0.start > 1 && $0.start < length }) { chapter in
                        Rectangle().fill(.black).frame(width: 2.5).offset(x: width * chapter.start / length).blendMode(.destinationOut)
                    }
                }
                .compositingGroup()
                .frame(height: dragged == nil ? 7 : 12).clipShape(.capsule)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag in if player.duration > 0 { dragged = min(max(0, drag.location.x / width), 1) * length } }
                    .onEnded { _ in if let dragged { player.seek(to: dragged) }; dragged = nil })
                .animation(.snappy(duration: 0.2), value: dragged == nil)
            }
            .frame(height: 24)
            HStack {
                Text(Format.clock(position))
                Spacer()
                if let dragged, let name = player.item?.chapter(at: dragged)?.title { Text(name).lineLimit(1); Spacer() }
                Text("-" + Format.clock(length - position)).opacity(player.duration > 0 ? 1 : 0)
            }
            .font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(.white.opacity(0.75))
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel("موضع التشغيل")
        .accessibilityValue("\(Format.clock(position)) من \(Format.clock(player.duration))")
        .accessibilityAdjustableAction { $0 == .increment ? player.skipForward() : player.skipBack() }
        .accessibilityIdentifier("scrubber")
    }
}

private struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = .systemOrange
        return view
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

/// Turns the screen right down while a video plays, without covering the video.
@MainActor @Observable
final class ScreenDimmer {
    private(set) var isDimmed = false
    @ObservationIgnored private var earlier: CGFloat = 0.5

    private var screen: UIScreen? { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first }

    init() {
        // Leaving the app must never leave the phone dark.
        NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restore() }
        }
    }

    func toggle() {
        guard !isDimmed, let screen else { restore(); return }
        earlier = screen.brightness
        screen.brightness = 0
        isDimmed = true
    }

    func restore() {
        guard isDimmed else { return }
        screen?.brightness = earlier
        isDimmed = false
    }
}
