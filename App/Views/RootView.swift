import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Player.self) private var player
    @Environment(Downloader.self) private var downloads
    @Namespace private var stage

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            Tab("الرئيسية", systemImage: "house.fill", value: AppTab.home) { HomeView() }
            Tab("مكتبتي", systemImage: "folder.fill", value: AppTab.library) { LibraryView() }
            Tab("بودكاست", systemImage: "mic.fill", value: AppTab.podcasts) { PodcastsView() }
            Tab("يوتيوب", systemImage: "play.rectangle.fill", value: AppTab.youtube) { YouTubeView() }
            Tab("بحث", systemImage: "magnifyingglass", value: AppTab.search, role: .search) { SearchView() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory {
            MiniPlayer()
                .matchedTransitionSource(id: "player", in: stage)
        }
        .overlay {
            if player.item?.isYouTube == true, !model.isPlayerShown { FloatingVideo() }
        }
        .fullScreenCover(isPresented: $model.isPlayerShown) {
            PlayerView()
                .navigationTransition(.zoom(sourceID: "player", in: stage))
        }
        .alert("MY Pod", isPresented: notice, presenting: message) { _ in Button("حسنًا") {} } message: { Text($0) }
        .preferredColorScheme(model.settings.appearance.scheme)
    }

    /// Whatever needs saying, from any part of the app.
    private var message: String? { model.notice ?? player.problem ?? downloads.problem }

    private var notice: Binding<Bool> {
        // The full player shows playback problems itself.
        Binding { message != nil && !model.isPlayerShown } set: { shown in
            if !shown { model.notice = nil; player.problem = nil; downloads.problem = nil }
        }
    }
}

struct MiniPlayer: View {
    @Environment(AppModel.self) private var model
    @Environment(Player.self) private var player
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        HStack(spacing: 10) {
            Button { if player.item != nil { model.isPlayerShown = true } } label: {
                HStack(spacing: 10) {
                    if let item = player.item {
                        Cover(item, corner: 7).frame(width: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            if placement != .inline { Text(subtitle(item)).font(.caption).foregroundStyle(.secondary).lineLimit(1).monospacedDigit() }
                        }
                    } else {
                        Image(systemName: "waveform").foregroundStyle(.secondary).frame(width: 32)
                        Text("لا شيء قيد التشغيل").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("miniPlayer")
            .accessibilityHint(player.item == nil ? "" : "يفتح المشغّل")

            if player.item != nil {
                Button(player.isPlaying ? "إيقاف مؤقت" : "تشغيل", systemImage: player.isPlaying ? "pause.fill" : "play.fill") { player.toggle() }
                    .font(.title3).contentTransition(.symbolEffect(.replace)).frame(width: 36, height: 36)
                if placement != .inline {
                    Button("تقديم", systemImage: Skip.symbol(forward: true, player.settings.skipForward)) { player.skipForward() }
                        .font(.title3).frame(width: 36, height: 36)
                }
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
    }

    private func subtitle(_ item: MediaItem) -> String {
        if player.sleep.mode == .countdown { return "النوم بعد \(Format.clock(player.sleep.remaining))" }
        if let note = player.sleep.note { return "النوم \(note)" }
        guard player.duration > 0 else { return item.author }
        return "بقي \(Format.clock(player.duration - player.position))"
    }
}

enum Skip {
    static func symbol(forward: Bool, _ seconds: Int) -> String {
        let base = forward ? "goforward" : "gobackward"
        return [5, 10, 15, 30, 45, 60].contains(seconds) ? "\(base).\(seconds)" : base
    }
}
