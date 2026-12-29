import SwiftUI

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @State private var mode = ListenMode.podcast
    @State private var picks: Pick?
    @State private var isPicking = false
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
                            NavigationLink(value: FolderRef(name: name, mode: mode)) { GroupRow(name: name, items: folders[name] ?? []) }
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
            }
            .listStyle(.plain)
            .overlay {
                if files.isEmpty {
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
            // The picker closes by itself, mostly before it hands over the files. They are added once both
            // have happened, because the message about them cannot show while the picker is open.
            .sheet(item: $picks, onDismiss: { isPicking = false; addPicked() }) { pick in
                FilePicker(isFolder: pick.isFolder) { urls in
                    if !urls.isEmpty { picked = (urls, pick) }
                    picks = nil
                    if !isPicking { addPicked() }
                }
                .ignoresSafeArea()
                .onAppear { isPicking = true }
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

/// A folder of lectures, the parts of a book, or an album.
private struct FolderView: View {
    let collection: FolderRef
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library

    var body: some View {
        let items = library.files(collection.mode).filter { $0.collection == collection.name }
        List {
            if let first = items.first {
                GroupHeader(name: collection.name, author: first.author, items: items) { model.play($0, in: items) }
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
                PlaylistMenu(items: items)
                let other: ListenMode = collection.mode == .podcast ? .music : .podcast
                Button("نقل المجلد إلى \(other.name)", systemImage: other == .music ? "music.note" : "mic") {
                    items.forEach { library.update($0.id) { $0.mode = other } }
                }
            }
        }
    }
}
