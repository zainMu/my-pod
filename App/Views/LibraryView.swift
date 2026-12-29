import SwiftUI

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @State private var mode = ListenMode.podcast
    @State private var picks: Pick?
    @State private var picked: (urls: [URL], pick: Pick)?

    /// What the file picker was opened for.
    struct Pick: Identifiable, Hashable {
        var mode: ListenMode
        var isFolder: Bool
        var id: Self { self }
    }

    var body: some View {
        NavigationStack {
            let files = library.files(mode)
            let folders = Dictionary(grouping: files.filter { !$0.collection.isEmpty }, by: \.collection)
            List {
                Picker("النوع", selection: $mode) {
                    ForEach(ListenMode.allCases, id: \.self) { Text($0.name) }
                }
                .pickerStyle(.segmented).listRowBackground(Color.clear).listRowSeparator(.hidden)

                if !folders.isEmpty {
                    Section("المجلدات") {
                        ForEach(folders.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, id: \.self) { name in
                            NavigationLink(value: FolderRef(name: name, mode: mode)) { FolderRow(name: name, items: folders[name] ?? []) }
                                .listRowBackground(Color.clear)
                        }
                    }
                }
                let loose = files.filter { $0.collection.isEmpty }.sorted { $0.addedAt > $1.addedAt }
                if !loose.isEmpty {
                    Section(folders.isEmpty ? "" : "ملفات") {
                        ForEach(loose) { item in
                            ItemRow(item: item) { model.play(item, in: item.mode == .music ? loose : []) }
                                .listRowBackground(Color.clear)
                                .swipeActions { Button("حذف", systemImage: "trash", role: .destructive) { model.delete(item) } }
                        }
                    }
                }
                if !library.downloads.isEmpty, mode == .podcast {
                    Section("حلقات محمّلة") {
                        ForEach(library.downloads) { item in ItemRow(item: item) { model.play(item) }.listRowBackground(Color.clear) }
                    }
                }
            }
            .listStyle(.plain)
            .overlay {
                if files.isEmpty, mode == .music || library.downloads.isEmpty {
                    ContentUnavailableView {
                        Label(mode == .podcast ? "لا ملفات بعد" : "لا موسيقى بعد", systemImage: mode == .podcast ? "waveform" : "music.note")
                    } description: {
                        Text("أضف ملفات من هاتفك أو iCloud Drive. لإضافة مجلد كامل، افتحه ثم حدّد كل ما فيه.\nأو انسخها إلى مجلد MY Pod في تطبيق الملفات.")
                    } actions: {
                        Button("اختيار ملفات") { picks = Pick(mode: mode, isFolder: false) }.buttonStyle(.glassProminent)
                        if Signature.isOwn { Button("اختيار مجلد") { picks = Pick(mode: mode, isFolder: true) }.buttonStyle(.glass) }
                    }
                }
            }
            .ambientPage()
            .navigationTitle("مكتبتي")
            .navigationDestination(for: FolderRef.self) { FolderView(collection: $0) }
            .refreshable { await model.files.rescan() }
            .toolbar {
                if model.files.isWorking { ToolbarItem(placement: .topBarLeading) { ProgressView() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("إضافة", systemImage: "plus") {
                        ForEach(ListenMode.allCases, id: \.self) { mode in
                            Section("كـ\(mode.name)") {
                                Button("ملفات", systemImage: mode == .podcast ? "waveform" : "music.note") { picks = Pick(mode: mode, isFolder: false) }
                                if Signature.isOwn { Button("مجلد كامل", systemImage: "folder") { picks = Pick(mode: mode, isFolder: true) } }
                            }
                        }
                    }
                }
            }
            // The files are added once the picker is gone, so that the message about them can show.
            .sheet(item: $picks, onDismiss: addPicked) { pick in
                FilePicker(isFolder: pick.isFolder) { urls in
                    if !urls.isEmpty { picked = (urls, pick) }
                    picks = nil
                }
                .ignoresSafeArea()
            }
        }
    }

    private func addPicked() {
        guard let picked else { return }
        self.picked = nil
        mode = picked.pick.mode
        model.addFiles(picked.urls, as: picked.pick.mode, moving: !picked.pick.isFolder)
    }
}

struct FolderRef: Hashable {
    var name: String
    var mode: ListenMode
}

private struct FolderRow: View {
    let name: String
    let items: [MediaItem]
    var body: some View {
        HStack(spacing: 12) {
            Cover(items[0], corner: 10).frame(width: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.body.weight(.medium)).lineLimit(2)
                Text(details).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        let heard = items.filter(\.isFinished).count
        let length = Format.length(items.reduce(0) { $0 + $1.duration })
        return [Format.files(items.count), heard > 0 ? "سمعت \(heard)" : length].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// A folder of lectures, the parts of a book, or an album.
private struct FolderView: View {
    let collection: FolderRef
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player

    var body: some View {
        let items = library.files(collection.mode).filter { $0.collection == collection.name }
        List {
            if let first = items.first {
                VStack(spacing: 14) {
                    Cover(first, corner: 24).frame(width: 180)
                    if !first.author.isEmpty { Text(first.author).font(.subheadline).foregroundStyle(.secondary) }
                    GlassEffectContainer(spacing: 12) {
                        HStack(spacing: 12) {
                            Button { model.play(next(in: items), in: items) } label: {
                                HStack(spacing: 8) { Image(systemName: "play.fill"); Text(items.contains(where: \.isStarted) ? "أكمل" : "تشغيل") }.fontWeight(.semibold).frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glassProminent)
                            if collection.mode == .music {
                                Button {
                                    player.setShuffled(true)
                                    items.randomElement().map { model.play($0, in: items) }
                                } label: { HStack(spacing: 8) { Image(systemName: "shuffle"); Text("عشوائي") }.fontWeight(.semibold).frame(maxWidth: .infinity) }
                                .buttonStyle(.glass)
                            }
                        }
                        .controlSize(.large)
                    }
                }
                .frame(maxWidth: .infinity).listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            ForEach(items) { item in
                ItemRow(item: item, showsAuthor: false) { model.play(item, in: items) }
                    .listRowBackground(Color.clear)
                    .swipeActions { Button("حذف", systemImage: "trash", role: .destructive) { model.delete(item) } }
            }
        }
        .listStyle(.plain)
        .ambientPage()
        .navigationTitle(collection.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu("خيارات", systemImage: "ellipsis") {
                let other: ListenMode = collection.mode == .podcast ? .music : .podcast
                Button("نقل المجلد إلى \(other.name)", systemImage: other == .music ? "music.note" : "mic") {
                    items.forEach { library.update($0.id) { $0.mode = other } }
                }
            }
        }
    }

    /// The one being listened to, else the first unheard, else the first.
    private func next(in items: [MediaItem]) -> MediaItem {
        items.filter(\.isStarted).max { ($0.lastPlayedAt ?? .distantPast) < ($1.lastPlayedAt ?? .distantPast) }
            ?? items.first { !$0.isFinished } ?? items[0]
    }
}
