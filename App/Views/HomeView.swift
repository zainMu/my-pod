import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @State private var showsSettings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if let record = library.sleepRecord, record.date > .now.addingTimeInterval(-86400), let item = library.items[record.itemID] {
                        SleptCard(record: record, item: item)
                    }
                    let started = library.inProgress
                    if let first = started.first {
                        ContinueCard(item: first)
                        if started.count > 1 {
                            VStack(spacing: 14) {
                                SectionTitle("أكمل الاستماع")
                                ForEach(started.dropFirst().prefix(5)) { item in ItemRow(item: item) { model.play(item) } }
                            }
                        }
                    }
                    if started.isEmpty { StartCard() }
                }
                .padding(.horizontal, 20).padding(.bottom, 24)
            }
            .ambientPage()
            .navigationTitle("MY Pod")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("الإعدادات", systemImage: "gearshape") { showsSettings = true }
                }
            }
            .sheet(isPresented: $showsSettings) { SettingsView() }
        }
    }
}

/// The item the user is most likely here for.
private struct ContinueCard: View {
    let item: MediaItem
    @Environment(AppModel.self) private var model
    @Environment(Player.self) private var player

    private var isCurrent: Bool { player.currentID == item.id }
    private var left: Double { item.duration - (isCurrent ? player.position : item.position) }

    var body: some View {
        HStack(spacing: 16) {
            Cover(item, corner: 16).frame(width: 104)
            VStack(alignment: .leading, spacing: 6) {
                Text(item.title).font(.headline).lineLimit(2)
                Text(item.author.isEmpty ? item.collection : item.author).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 2)
                HStack(spacing: 10) {
                    Button { isCurrent ? player.toggle() : model.play(item) } label: {
                        Label(isCurrent && player.isPlaying ? "إيقاف" : "أكمل", systemImage: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.glassProminent)
                    .accessibilityIdentifier("continue")
                    if item.duration > 0 { Text("بقي \(Format.length(left))").font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }
}

/// After the sleep timer stopped playback: go back to where the user was surely awake.
private struct SleptCard: View {
    let record: SleepRecord
    let item: MediaItem
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("توقّف بمؤقت النوم", systemImage: "moon.zzz.fill").font(.headline)
                Spacer()
                Button("إخفاء", systemImage: "xmark") { withAnimation { library.sleepRecord = nil } }
                    .labelStyle(.iconOnly).foregroundStyle(.secondary).frame(width: 32, height: 32)
            }
            Text(item.title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            HStack(spacing: 10) {
                Button("من لحظة ضبط المؤقت \(Format.clock(record.startPosition))") { model.returnToSleepStart(record, at: record.startPosition) }
                    .buttonStyle(.glassProminent)
                Button("من \(Format.clock(record.stopPosition))") { model.returnToSleepStart(record, at: record.stopPosition) }
                    .buttonStyle(.glass)
            }
            .font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }
}

/// Shown while nothing is under way: the way to the user's files.
private struct StartCard: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library

    var body: some View {
        let count = library.items.count
        Button { model.tab = .library } label: {
            HStack(spacing: 14) {
                Image(systemName: "folder.fill").font(.title2).foregroundStyle(.tint).frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(count == 0 ? "أضف ملفاتك الصوتية" : "اختر ما تسمعه").font(.headline)
                    Text(count == 0 ? "محاضرات وكتب مسموعة وتسجيلات" : "في مكتبتك \(Format.files(count))").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.forward").foregroundStyle(.tertiary)
            }
            .padding(18).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
        .accessibilityIdentifier("start")
    }
}
