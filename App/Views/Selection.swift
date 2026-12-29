import SwiftUI

/// Several files chosen on a page, to do something with all of them.
struct Selection {
    var editMode = EditMode.inactive
    /// Ids of files. On the library page also names of folders.
    var chosen: Set<String> = []
    var isOn: Bool { editMode.isEditing }
}

/// Lets the list of a page choose files, with a bar of what can be done with them.
struct Selecting: ViewModifier {
    @Binding var selection: Selection
    /// The title of the page while nothing is being chosen.
    let title: String
    /// Everything on the page that can be chosen.
    let all: Set<String>
    /// The chosen files.
    let files: [MediaItem]
    var start = "تحديد"
    /// On the page of a playlist: takes files out of it. Elsewhere they can be deleted.
    var remove: (([MediaItem]) -> Void)?

    func body(content: Content) -> some View {
        let hasAll = selection.chosen.isSuperset(of: all)
        content
            .environment(\.editMode, $selection.editMode)
            .navigationTitle(!selection.isOn ? title : files.isEmpty ? "حدّد الملفات" : Format.files(files.count))
            .navigationBarBackButtonHidden(selection.isOn)
            .toolbar {
                if selection.isOn {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(hasAll ? "إلغاء التحديد" : "تحديد الكل") { selection.chosen = hasAll ? [] : all }
                    }
                    ToolbarItem(placement: .topBarTrailing) { Button("تم", systemImage: "checkmark", action: finish) }
                } else if !all.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(start) { withAnimation { selection.editMode = .active } }
                    }
                }
            }
            .safeAreaBar(edge: .bottom) {
                if selection.isOn { SelectionBar(files: files, remove: remove, done: finish) }
            }
    }

    private func finish() { withAnimation { selection = Selection() } }
}

private struct SelectionBar: View {
    let files: [MediaItem]
    let remove: (([MediaItem]) -> Void)?
    let done: () -> Void
    @Environment(AppModel.self) private var model
    @State private var asksToDelete = false

    var body: some View {
        HStack(spacing: 0) {
            Menu { PlaylistChoices(items: files, done: done) } label: { label("إضافة لقائمة", "music.note.list") }
            Menu { FolderChoices(items: files, done: done) } label: { label("نقل لمجلد", "folder") }
            Menu { ItemActions(items: files, isInBar: true, done: done) } label: { label("المزيد", "ellipsis") }
            Button { if let remove { remove(files); done() } else { asksToDelete = true } } label: {
                label(remove == nil ? "حذف" : "إزالة", remove == nil ? "trash" : "minus.circle").foregroundStyle(.red)
            }
            .accessibilityIdentifier("removeChosen")
            .confirmationDialog("سيُحذف \(Format.files(files.count)) من MY Pod. لا يمكن التراجع.", isPresented: $asksToDelete, titleVisibility: .visible) {
                Button("حذف", role: .destructive) { model.delete(files); done() }
            }
        }
        .buttonStyle(.plain)
        .disabled(files.isEmpty)
        .padding(.horizontal, 8).padding(.vertical, 9)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, 20).padding(.bottom, 8)
    }

    private func label(_ text: String, _ symbol: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.title3).frame(height: 24).accessibilityHidden(true)
            Text(text).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity).contentShape(.rect)
        .opacity(files.isEmpty ? 0.35 : 1)
    }
}

/// Where files can be moved to.
struct FolderChoices: View {
    let items: [MediaItem]
    var done: () -> Void = {}
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library

    var body: some View {
        Button("مجلد جديد", systemImage: "folder.badge.plus") { model.askForName(.folder(newName, of: items), then: done) }
        if items.contains(where: { !$0.collection.isEmpty }) {
            Button("إخراج من المجلد", systemImage: "folder.badge.minus") { model.move(items, to: ""); done() }
        }
        Section {
            ForEach(folders, id: \.self) { name in Button(name) { model.move(items, to: name); done() } }
        }
    }

    /// What the names of the files have in common.
    private var newName: String {
        let name = FileLibrary.sharedName(of: items.map { ($0.path as NSString).lastPathComponent }) ?? ""
        return items.contains { $0.collection == name } ? "" : name
    }

    /// The folders of the same kind, without the one that all the files are in already.
    private var folders: [String] {
        let kinds = Set(items.map(\.mode)), now = Set(items.map(\.collection))
        let all = Set(library.files().filter { kinds.contains($0.mode) && !$0.collection.isEmpty }.map(\.collection))
        return (now.count == 1 ? all.subtracting(now) : all).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

/// Asks for a name, over the pages or over the player, whichever is in front.
struct NameQuestion: ViewModifier {
    let overPlayer: Bool
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var model = model
        content.alert(title, isPresented: isPresented, presenting: model.naming) { naming in
            TextField(example, text: $model.typedName)
            Button("حفظ") { model.saveName(of: naming) }
            Button("إلغاء", role: .cancel) {}
        }
    }

    private var isPresented: Binding<Bool> {
        Binding { model.isNaming && model.isPlayerShown == overPlayer } set: { if !$0 { model.isNaming = false } }
    }

    private var title: String {
        switch model.naming {
        case .folder: "اسم المجلد"
        case .file: "اسم الملف"
        default: "اسم القائمة"
        }
    }

    private var example: String {
        switch model.naming {
        case .folder: "مثل: محاضرات"
        case .file: "الاسم"
        default: "مثل: قبل النوم"
        }
    }
}
