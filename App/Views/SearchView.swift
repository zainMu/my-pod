import SwiftUI

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @State private var text = ""

    var body: some View {
        let found = matches
        NavigationStack {
            List(found) { item in ItemRow(item: item) { model.play(item) }.listRowBackground(Color.clear) }
                .listStyle(.plain)
                .overlay {
                    if text.isEmpty {
                        ContentUnavailableView("ابحث في ملفاتك", systemImage: "magnifyingglass", description: Text("باسم الملف أو المجلد أو المتحدث."))
                    } else if found.isEmpty { ContentUnavailableView.search(text: text) }
                }
                .ambientPage()
                .navigationTitle("بحث")
                .searchable(text: $text, prompt: "اسم الملف أو المجلد")
        }
    }

    private var matches: [MediaItem] {
        guard !text.isEmpty else { return [] }
        return library.files().filter {
            $0.title.localizedStandardContains(text) || $0.author.localizedStandardContains(text) || $0.collection.localizedStandardContains(text)
        }
    }
}
