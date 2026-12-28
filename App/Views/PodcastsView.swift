import SwiftUI

struct PodcastsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @State private var popular: [ShowEntry] = []
    @State private var problem: String?
    @State private var asksForLink = false
    @State private var link = ""
    @State private var path: [ShowRoute] = []
    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 16, alignment: .top)]

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    let followed = library.shows(.podcast)
                    if !followed.isEmpty {
                        VStack(spacing: 14) {
                            SectionTitle("أتابعها")
                            LazyVGrid(columns: columns, spacing: 18) {
                                ForEach(followed) { show in
                                    NavigationLink(value: ShowRoute.saved(show.id)) { ShowTile(title: show.title, author: show.author, artworkURL: show.artworkURL) }
                                }
                            }
                        }
                    }
                    VStack(spacing: 14) {
                        SectionTitle("الأكثر استماعًا")
                        if popular.isEmpty {
                            if let problem {
                                ContentUnavailableView { Label("لا اتصال", systemImage: "wifi.slash") } description: { Text(problem) } actions: {
                                    Button("إعادة المحاولة") { Task { await loadPopular() } }.buttonStyle(.glass)
                                }
                            } else { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
                        }
                        LazyVGrid(columns: columns, spacing: 18) {
                            ForEach(popular) { entry in
                                NavigationLink(value: ShowRoute.found(entry)) { ShowTile(title: entry.title, author: entry.author, artworkURL: entry.artworkURL) }
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20).padding(.bottom, 24)
            }
            .ambientPage()
            .navigationTitle("بودكاست")
            .navigationDestination(for: ShowRoute.self) { ShowView(route: $0) }
            .refreshable { await model.podcasts.refresh(all: true) }
            .task { if popular.isEmpty { await loadPopular() } }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("إضافة رابط RSS", systemImage: "plus") { asksForLink = true } }
            }
            .alert("إضافة بودكاست برابط RSS", isPresented: $asksForLink) {
                TextField("https://…", text: $link).keyboardType(.URL).textInputAutocapitalization(.never)
                Button("فتح") { open(link); link = "" }
                Button("إلغاء", role: .cancel) { link = "" }
            }
        }
    }

    private func open(_ text: String) {
        guard let entry = ShowEntry(link: text) else { model.notice = "هذا الرابط غير صحيح."; return }
        path.append(.found(entry))
    }

    private func loadPopular() async {
        problem = nil
        do { popular = try await model.podcasts.popular() } catch { problem = Failure.text(for: error) }
    }
}

extension ShowEntry {
    init?(link: String) {
        var text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("feed://") { text = "https://" + text.dropFirst(7) }
        if !text.lowercased().hasPrefix("http") { text = "https://" + text }
        guard let url = URL(string: text), let host = url.host(), host.contains(".") || host == "localhost" else { return nil }
        self.init(id: url.absoluteString, title: host, feedURL: url)
    }
}

enum ShowRoute: Hashable {
    case saved(String)
    case found(ShowEntry)
    case link(String)
}

/// A podcast, a YouTube channel or a playlist, followed or not.
struct ShowView: View {
    let route: ShowRoute
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @State private var loaded: Show?
    @State private var problem: String?
    @State private var filter = ""
    @State private var palette: Palette?
    @State private var showsWholeSummary = false

    private var show: Show? {
        if case .saved(let id) = route { return library.show(id) }
        return loaded.map { library.show($0.id) ?? $0 }
    }

    var body: some View {
        Group {
            if let show { content(show) }
            else if let problem {
                ContentUnavailableView { Label("تعذّر الفتح", systemImage: "exclamationmark.triangle") } description: { Text(problem) } actions: {
                    Button("إعادة المحاولة") { Task { await load() } }.buttonStyle(.glass)
                }
            } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func content(_ show: Show) -> some View {
        let isFollowed = library.show(show.id) != nil
        return List {
            VStack(spacing: 14) {
                Cover(url: show.artworkURL, seed: show.title, corner: 24).frame(width: 170)
                VStack(spacing: 4) {
                    Text(show.title).font(.title2.bold()).multilineTextAlignment(.center)
                    if !show.author.isEmpty, show.author != show.title { Text(show.author).font(.subheadline).foregroundStyle(.secondary) }
                }
                Button { isFollowed ? library.unfollow(show.id) : library.follow(show) } label: {
                    // Not a Label: inside a list its icon takes the tint, which is also the color of the button.
                    HStack(spacing: 8) {
                        Image(systemName: isFollowed ? "checkmark" : "plus")
                        Text(isFollowed ? "تتابعه" : "متابعة")
                    }
                    .fontWeight(.semibold).frame(minWidth: 120)
                }
                .followStyle(isFollowed).controlSize(.large)
                .sensoryFeedback(.success, trigger: isFollowed)
                if !show.summary.isEmpty {
                    Text(show.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(showsWholeSummary ? nil : 3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onTapGesture { withAnimation { showsWholeSummary.toggle() } }
                }
            }
            .frame(maxWidth: .infinity).listRowBackground(Color.clear).listRowSeparator(.hidden)

            Section(Format.episodes(show.episodes.count)) {
                ForEach(show.episodes.filter { filter.isEmpty || $0.title.localizedStandardContains(filter) }) { episode in
                    if let item = library.item(for: episode, of: show) {
                        ItemRow(item: item) { model.play(episode, of: show) }
                            .listRowBackground(Color.clear)
                            .swipeActions(edge: .leading) { Button("الانتظار", systemImage: "text.append") { model.player.addToQueue(item) }.tint(.accentColor) }
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background { AmbientBackground(palette: palette) }
        .searchable(text: $filter, prompt: "ابحث في الحلقات")
        .refreshable { await reload(show) }
        .task(id: show.artworkURL) {
            guard let url = show.artworkURL, let image = await ArtworkStore.shared.image(.remote(url)) else { return }
            palette = Palette(of: image)
        }
    }

    private func load() async {
        guard loaded == nil else { return }
        problem = nil
        do {
            switch route {
            case .saved: break
            case .found(let entry): loaded = try await model.podcasts.open(entry)
            case .link(let text):
                guard let link = YouTubeLink.parse(text) else { throw Failure("هذا الرابط غير صحيح.") }
                loaded = try await model.youtube.show(link)
            }
        } catch { problem = Failure.text(for: error) }
    }

    private func reload(_ show: Show) async {
        guard let url = URL(string: show.id), var fresh = try? await model.podcasts.load(url) else { return }
        fresh = show.merged(with: fresh)
        if show.kind == .youtube { fresh.artworkURL = show.artworkURL }
        if library.show(show.id) != nil { library.follow(fresh) } else { loaded = fresh }
    }
}

private extension View {
    @ViewBuilder func followStyle(_ isFollowed: Bool) -> some View {
        if isFollowed { buttonStyle(.glass) } else { buttonStyle(.glassProminent) }
    }
}
