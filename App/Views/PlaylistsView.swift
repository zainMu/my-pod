import SwiftUI

struct PlaylistsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.openPlaylists) {
            List(library.playlists) { playlist in
                NavigationLink(value: playlist.id) { GroupRow(name: playlist.name, items: library.items(in: playlist)) }
                    .listRowBackground(Color.clear)
                    .swipeActions(allowsFullSwipe: false) {
                        Button("حذف", systemImage: "trash", role: .destructive) { library.deletePlaylist(playlist.id) }
                    }
            }
            .listStyle(.plain)
            .overlay {
                if library.playlists.isEmpty {
                    ContentUnavailableView {
                        Label("لا قوائم بعد", systemImage: "music.note.list")
                    } description: {
                        Text("اجمع في قائمة ما تريد سماعه بالتتابع، من أي مجلد.")
                    } actions: {
                        Button("إنشاء قائمة") { model.askForName(of: Playlist()) }.buttonStyle(.glassProminent)
                    }
                }
            }
            .ambientPage()
            .navigationTitle("قوائم التشغيل")
            .navigationDestination(for: UUID.self) { PlaylistView(id: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("قائمة جديدة", systemImage: "plus") { model.askForName(of: Playlist()) }
                }
            }
        }
    }
}

private struct PlaylistView: View {
    let id: UUID
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @State private var editMode = EditMode.inactive
    @State private var isAdding = false

    var body: some View {
        let playlist = library.playlist(id) ?? Playlist()
        let items = library.items(in: playlist)
        List {
            if !items.isEmpty {
                GroupHeader(name: playlist.name, items: items) { model.play($0, in: items, isPlaylist: true) }
            }
            ForEach(items) { item in
                ItemRow(item: item) { model.play(item, in: items, isPlaylist: true) }
                    .listRowBackground(Color.clear)
                    .swipeActions { Button("إزالة من القائمة", systemImage: "minus.circle") { keep(items.filter { $0.id != item.id }) }.tint(.red) }
            }
            .onMove { from, to in
                var moved = items
                moved.move(fromOffsets: from, toOffset: to)
                keep(moved)
            }
            .onDelete { gone in
                var left = items
                left.remove(atOffsets: gone)
                keep(left)
            }
        }
        .listStyle(.plain)
        .environment(\.editMode, $editMode)
        .overlay {
            if items.isEmpty {
                ContentUnavailableView {
                    Label("القائمة فارغة", systemImage: "music.note.list")
                } description: {
                    Text("أضف إليها ملفات من مكتبتك، ثم رتّبها كما تريد.")
                } actions: {
                    Button("إضافة ملفات") { isAdding = true }.buttonStyle(.glassProminent)
                }
            }
        }
        .ambientPage()
        .navigationTitle(playlist.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !items.isEmpty {
                    Button(editMode.isEditing ? "تم" : "ترتيب", systemImage: editMode.isEditing ? "checkmark" : "arrow.up.arrow.down") {
                        withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                    }
                    Button("إضافة ملفات", systemImage: "plus") { isAdding = true }
                }
                Menu("خيارات", systemImage: "ellipsis") {
                    Button("تغيير الاسم", systemImage: "pencil") { model.askForName(of: playlist) }
                    Button("حذف القائمة", systemImage: "trash", role: .destructive) {
                        model.openPlaylists = []
                        library.deletePlaylist(id)
                    }
                }
            }
        }
        .sheet(isPresented: $isAdding) { FileChooser(playlist: playlist) }
    }

    private func keep(_ items: [MediaItem]) { library.update(id) { $0.items = items.map(\.id) } }
}

/// Picks files of the library for a playlist.
private struct FileChooser: View {
    let playlist: Playlist
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<String> = []

    var body: some View {
        let files = library.files().filter { !playlist.items.contains($0.id) }
        let folders = Dictionary(grouping: files, by: \.collection)
        NavigationStack {
            List(selection: $chosen) {
                ForEach(folders.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, id: \.self) { name in
                    let items = folders[name] ?? []
                    Section {
                        ForEach(items) { item in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).lineLimit(2)
                                if item.duration > 0 { Text(Format.length(item.duration)).font(.footnote).foregroundStyle(.secondary) }
                            }
                        }
                    } header: {
                        HStack {
                            Text(name.isEmpty ? "ملفات بلا مجلد" : name)
                            Spacer()
                            let ids = Set(items.map(\.id))
                            Button(chosen.isSuperset(of: ids) ? "إلغاء التحديد" : "تحديد الكل") {
                                if chosen.isSuperset(of: ids) { chosen.subtract(ids) } else { chosen.formUnion(ids) }
                            }
                            .font(.subheadline)
                        }
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .overlay {
                if files.isEmpty {
                    ContentUnavailableView("لا ملفات أخرى", systemImage: "waveform", description: Text("أضف ملفات من صفحة مكتبتي أولًا."))
                }
            }
            .navigationTitle(chosen.isEmpty ? "إضافة ملفات" : Format.files(chosen.count))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("إضافة", systemImage: "checkmark") {
                        library.add(files.filter { chosen.contains($0.id) }, to: playlist.id)
                        dismiss()
                    }
                    .disabled(chosen.isEmpty)
                    .accessibilityIdentifier("addChosen")
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(model.settings.appearance.scheme)
    }
}

/// Puts files in a playlist, from any menu.
struct PlaylistMenu: View {
    let items: [MediaItem]
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library

    var body: some View {
        Menu("إضافة إلى قائمة تشغيل", systemImage: "music.note.list") {
            Button("قائمة جديدة", systemImage: "plus") { model.askForName(of: Playlist(items: items.map(\.id))) }
            Section {
                ForEach(library.playlists) { playlist in
                    Button(playlist.name) {
                        library.add(items, to: playlist.id)
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    }
                }
            }
        }
    }
}

/// Asks for the name of a playlist, over the pages or over the player, whichever is in front.
struct PlaylistNaming: ViewModifier {
    let overPlayer: Bool
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var model = model
        content.alert("اسم القائمة", isPresented: isPresented, presenting: model.naming) { playlist in
            TextField("مثل: قبل النوم", text: $model.playlistName)
            Button("حفظ") { model.save(playlist, named: model.playlistName) }
            Button("إلغاء", role: .cancel) {}
        }
    }

    private var isPresented: Binding<Bool> {
        Binding { model.naming != nil && model.isPlayerShown == overPlayer } set: { if !$0 { model.naming = nil } }
    }
}
