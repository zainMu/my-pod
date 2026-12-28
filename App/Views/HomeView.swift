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
                    let news = latest
                    if !news.isEmpty {
                        VStack(spacing: 14) {
                            SectionTitle("أحدث الحلقات")
                            ForEach(news) { item in ItemRow(item: item) { model.play(item) } }
                        }
                    }
                    if started.isEmpty && news.isEmpty { StartCard() }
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

    /// The newest unheard episode of each followed show.
    private var latest: [MediaItem] {
        library.shows.compactMap { show in
            show.episodes.first.flatMap { library.item(for: $0, of: show) }
        }
        .filter { !$0.isFinished && !$0.isStarted }
        .sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
        .prefix(8).map { $0 }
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

/// First launch: what the user can put in.
private struct StartCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("ابدأ بإضافة ما تسمعه").font(.title2.bold())
            choice("ملفات صوت من الهاتف", "محاضرات وكتب مسموعة وتسجيلات", "folder.fill", .library)
            choice("بودكاست", "ابحث واشترك ونزّل الحلقات", "mic.fill", .podcasts)
            choice("فيديو أو قناة يوتيوب", "الصق الرابط واستمع", "play.rectangle.fill", .youtube)
        }
    }

    private func choice(_ title: String, _ details: String, _ symbol: String, _ tab: AppTab) -> some View {
        Button { model.tab = tab } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.title2).foregroundStyle(.tint).frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(details).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.forward").foregroundStyle(.tertiary)
            }
            .padding(18).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
    }
}
