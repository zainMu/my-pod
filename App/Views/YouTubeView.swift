import SwiftUI
import WebKit

struct YouTubeView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @State private var link = ""
    @State private var browses = false
    @State private var found: String?
    @State private var path: [ShowRoute] = []
    @FocusState private var isTyping: Bool

    var body: some View {
        NavigationStack(path: $path) {
            List {
                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: "link").foregroundStyle(.secondary)
                        TextField("رابط فيديو أو قائمة أو قناة", text: $link)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .focused($isTyping).submitLabel(.go).onSubmit(add)
                            .accessibilityIdentifier("youtubeLink")
                        if link.isEmpty {
                            PasteButton(payloadType: String.self) { texts in
                                Task { @MainActor in link = texts.first ?? ""; add() }
                            }
                            .labelStyle(.iconOnly).buttonBorderShape(.capsule)
                        } else { Button("إضافة", action: add).fontWeight(.semibold).buttonStyle(.borderless) }
                    }
                    .padding(.horizontal, 16).frame(minHeight: 54)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    Button { browses = true } label: { Label("تصفّح يوتيوب", systemImage: "safari").frame(maxWidth: .infinity) }
                        .buttonStyle(.glass).controlSize(.large)
                }
                .listRowBackground(Color.clear).listRowSeparator(.hidden)

                let channels = library.shows(.youtube)
                if !channels.isEmpty {
                    Section("القنوات والقوائم") {
                        ForEach(channels) { show in
                            NavigationLink(value: ShowRoute.saved(show.id)) {
                                HStack(spacing: 12) {
                                    Cover(url: show.artworkURL, seed: show.title, corner: 28).frame(width: 56)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(show.title).font(.body.weight(.medium)).lineLimit(1)
                                        if let newest = show.episodes.first { Text(newest.title).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                                    }
                                }
                            }
                            .swipeActions { Button("إلغاء المتابعة", role: .destructive) { library.unfollow(show.id) } }
                            .listRowBackground(Color.clear)
                        }
                    }
                }
                let videos = library.savedVideos
                if !videos.isEmpty {
                    Section("فيديوهات محفوظة") {
                        ForEach(videos) { item in
                            ItemRow(item: item) { model.play(item) }
                                .listRowBackground(Color.clear)
                                .swipeActions { Button("إزالة", systemImage: "trash", role: .destructive) { model.delete(item) } }
                        }
                    }
                }
                Section {
                    Label("يعمل يوتيوب والتطبيق مفتوح والفيديو ظاهر. للاستماع والشاشة مقفلة، ابحث عن البرنامج نفسه في تبويب بودكاست.", systemImage: "info.circle")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .ambientPage()
            .navigationTitle("يوتيوب")
            .navigationDestination(for: ShowRoute.self) { ShowView(route: $0) }
            .refreshable { await model.podcasts.refresh(all: true) }
            // The player opens once the site is gone, because iOS shows one full page at a time.
            .fullScreenCover(isPresented: $browses) {
                if let found { link = found; add() }
                found = nil
            } content: { YouTubeBrowser { found = $0 } }
        }
    }

    private func add() {
        isTyping = false
        let text = link
        guard !text.isEmpty else { return }
        switch YouTubeLink.parse(text) {
        case .video(let id, let start):
            model.addVideo(id, start: start)
            link = ""
        case .some: path.append(.link(text)); link = ""
        case nil: model.notice = "هذا ليس رابط يوتيوب. انسخ الرابط من زر المشاركة في يوتيوب ثم الصقه هنا."
        }
    }
}

/// The YouTube site, with a button that takes the open video or channel into the app.
private struct YouTubeBrowser: View {
    let choose: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var page = BrowserPage()

    var body: some View {
        NavigationStack {
            BrowserFrame(webView: page.webView)
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .bottom) {
                    if let found = page.found {
                        Button {
                            page.webView.stopLoading()
                            choose(found.address)
                            dismiss()
                        } label: { Label(found.label, systemImage: found.symbol).font(.headline).padding(.horizontal, 10) }
                        .buttonStyle(.glassProminent).controlSize(.large).padding(.bottom, 64)
                    }
                }
                .overlay(alignment: .top) {
                    if page.isLoading { ProgressView(value: page.progress).accessibilityLabel("يحمّل الصفحة") }
                }
                .animation(.snappy, value: page.address)
                .navigationTitle("يوتيوب").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("إغلاق", systemImage: "xmark") { dismiss() } }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("رجوع", systemImage: "chevron.backward") { page.webView.goBack() }.disabled(!page.canGoBack)
                    }
                }
        }
        .onDisappear { page.webView.loadHTMLString("", baseURL: nil) }
    }
}

@MainActor @Observable
private final class BrowserPage {
    @ObservationIgnored let webView: WKWebView
    private(set) var address = ""
    private(set) var canGoBack = false
    private(set) var isLoading = false
    private(set) var progress = 0.0
    @ObservationIgnored private var watches: [NSKeyValueObservation] = []

    init() {
        let setup = WKWebViewConfiguration()
        setup.allowsInlineMediaPlayback = true
        webView = WKWebView(frame: .zero, configuration: setup)
        webView.allowsBackForwardNavigationGestures = true
        // YouTube changes its address without loading a new page, which these still notice.
        watches = [
            webView.observe(\.url, options: .new) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.address = view.url?.absoluteString ?? "" }
            },
            webView.observe(\.canGoBack, options: .new) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.canGoBack = view.canGoBack }
            },
            webView.observe(\.isLoading, options: .new) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.isLoading = view.isLoading }
            },
            webView.observe(\.estimatedProgress, options: .new) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.progress = view.estimatedProgress }
            },
        ]
        var site = "https://m.youtube.com/"
        #if DEBUG
        site = Demo.value("-site") ?? site
        #endif
        webView.load(URLRequest(url: URL(string: site)!))
    }

    var found: (address: String, label: String, symbol: String)? {
        switch YouTubeLink.parse(address) {
        case .video: (address, "استمع في MY Pod", "headphones")
        case .playlist: (address, "افتح القائمة في MY Pod", "list.bullet")
        case .channel, .handle: (address, "افتح القناة في MY Pod", "person.crop.circle")
        case nil: nil
        }
    }
}

private struct BrowserFrame: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
