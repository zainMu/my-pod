import SwiftUI

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @State private var text = ""
    @State private var podcasts: [ShowEntry] = []
    @State private var isSearching = false
    @State private var problem: String?
    @State private var path: [ShowRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let link = YouTubeLink.parse(text) { linkRow(link).listRowBackground(Color.clear) }
                else if text.lowercased().hasPrefix("http"), let entry = ShowEntry(link: text) {
                    NavigationLink(value: ShowRoute.found(entry)) { Label("فتح كبودكاست (RSS)", systemImage: "dot.radiowaves.left.and.right") }
                        .listRowBackground(Color.clear)
                } else {
                    let mine = matches
                    if !mine.isEmpty {
                        Section("في مكتبتي") { ForEach(mine) { item in ItemRow(item: item) { model.play(item) }.listRowBackground(Color.clear) } }
                    }
                    if !podcasts.isEmpty {
                        Section("بودكاست") {
                            ForEach(podcasts) { entry in
                                NavigationLink(value: ShowRoute.found(entry)) {
                                    HStack(spacing: 12) {
                                        Cover(url: entry.artworkURL, seed: entry.title, corner: 10).frame(width: 56)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(entry.title).font(.body.weight(.medium)).lineLimit(2)
                                            Text(entry.author).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                }
                                .listRowBackground(Color.clear)
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .overlay {
                if text.isEmpty {
                    ContentUnavailableView("ابحث أو الصق رابطًا", systemImage: "magnifyingglass",
                                           description: Text("ملفاتك، وبرامج البودكاست، وروابط يوتيوب وRSS."))
                } else if isSearching, podcasts.isEmpty { ProgressView() }
                else if let problem { ContentUnavailableView("تعذّر البحث", systemImage: "wifi.slash", description: Text(problem)) }
                else if !isLink, podcasts.isEmpty, matches.isEmpty { ContentUnavailableView.search(text: text) }
            }
            .ambientPage()
            .navigationTitle("بحث")
            .navigationDestination(for: ShowRoute.self) { ShowView(route: $0) }
            .searchable(text: $text, prompt: "بودكاست أو ملف أو رابط")
            .task(id: text) { await search() }
            .onChange(of: model.pendingSearch, initial: true) {
                guard let pending = model.pendingSearch else { return }
                model.pendingSearch = nil
                text = pending
            }
        }
    }

    private var isLink: Bool { text.lowercased().hasPrefix("http") || YouTubeLink.parse(text) != nil }

    private var matches: [MediaItem] {
        guard !text.isEmpty else { return [] }
        return library.items.values.filter {
            $0.title.localizedStandardContains(text) || $0.author.localizedStandardContains(text) || $0.collection.localizedStandardContains(text)
        }
        .sorted { ($0.lastPlayedAt ?? $0.addedAt) > ($1.lastPlayedAt ?? $1.addedAt) }.prefix(20).map { $0 }
    }

    @ViewBuilder private func linkRow(_ link: YouTubeLink) -> some View {
        if case .video(let id, let start) = link {
            Button { Task { do { try await model.addVideo(id, start: start) } catch { model.notice = Failure.text(for: error) } } } label: {
                Label("تشغيل فيديو يوتيوب", systemImage: "play.rectangle.fill")
            }
            .accessibilityIdentifier("playLink")
        } else {
            NavigationLink(value: ShowRoute.link(text)) { Label("فتح القناة أو القائمة", systemImage: "play.rectangle.on.rectangle.fill") }
        }
    }

    private func search() async {
        problem = nil
        let term = text.trimmingCharacters(in: .whitespaces)
        guard term.count >= 2, !isLink else { podcasts = []; isSearching = false; return }
        isSearching = true
        // Wait for a pause in typing.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        do {
            let found = try await model.podcasts.search(term)
            guard !Task.isCancelled else { return }
            podcasts = found
        } catch {
            guard !Task.isCancelled else { return }
            podcasts = []
            problem = Failure.text(for: error)
        }
        isSearching = false
    }
}
