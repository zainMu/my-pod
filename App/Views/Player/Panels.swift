import SwiftUI

struct SleepPanel: View {
    @Environment(Player.self) private var player
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    private let choices = [5, 10, 15, 20, 30, 45, 60, 90]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    if player.sleep.isActive { running } else { setting }
                }
                .padding(.horizontal, 20).padding(.bottom, 20)
            }
            .navigationTitle("مؤقت النوم").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق", systemImage: "xmark") { dismiss() } } }
        }
        .presentationDetents([.fraction(0.72), .large])
    }

    @ViewBuilder private var setting: some View {
        @Bindable var settings = settings
        SleepDial(minutes: $settings.sleepMinutes).frame(width: 220, height: 220).padding(.top, 8)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
            ForEach(choices, id: \.self) { minutes in
                Button { withAnimation(.snappy) { settings.sleepMinutes = minutes } } label: {
                    Text("\(minutes)").font(.headline).monospacedDigit().frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.glass).tint(settings.sleepMinutes == minutes ? .orange : nil)
                .accessibilityLabel(Format.minutes(minutes))
            }
        }
        Button { start { player.startSleep(minutes: Double(settings.sleepMinutes)) } } label: {
            Text("إيقاف بعد \(Format.length(Double(settings.sleepMinutes) * 60))").font(.headline).frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.glassProminent).accessibilityIdentifier("startSleep")
        HStack(spacing: 12) {
            Button { start { player.startSleepAtItemEnd() } } label: { Text("نهاية المقطع").frame(maxWidth: .infinity, minHeight: 32) }
            if player.item?.chapters.isEmpty == false {
                Button { start { player.startSleepAtChapterEnd() } } label: { Text("نهاية الفصل").frame(maxWidth: .infinity, minHeight: 32) }
            }
        }
        .buttonStyle(.glass)
    }

    @ViewBuilder private var running: some View {
        let sleep = player.sleep
        ZStack {
            Circle().stroke(.primary.opacity(0.1), lineWidth: 14)
            if sleep.mode == .countdown {
                Circle().trim(from: 0, to: sleep.total > 0 ? sleep.remaining / sleep.total : 0)
                    .stroke(.orange.gradient, style: StrokeStyle(lineWidth: 14, lineCap: .round)).rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.5), value: sleep.remaining)
            }
            VStack(spacing: 4) {
                Image(systemName: "moon.zzz.fill").font(.title2).foregroundStyle(.orange)
                if sleep.mode == .countdown { Text(Format.clock(sleep.remaining)).font(.system(size: 46, weight: .semibold)).monospacedDigit().contentTransition(.numericText()) }
                else { Text(sleep.note ?? "").font(.headline).multilineTextAlignment(.center) }
                if !player.isPlaying { Text("متوقف مؤقتًا").font(.footnote).foregroundStyle(.secondary) }
            }
            .padding(24)
        }
        .frame(width: 220, height: 220).padding(.top, 8)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .combine)
        if sleep.mode == .countdown {
            HStack(spacing: 12) {
                ForEach([5, 10, 15], id: \.self) { minutes in
                    Button { player.extendSleep(minutes: Double(minutes)) } label: { Text("+\(minutes)").monospacedDigit().frame(maxWidth: .infinity, minHeight: 34) }
                        .accessibilityLabel("تمديد \(Format.minutes(minutes))")
                }
            }
            .font(.headline).buttonStyle(.glass)
            if player.settings.shakeToExtend {
                Text("في الدقيقة الأخيرة، هزّ الهاتف لتمديد 10 دقائق.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        Button(role: .destructive) { player.cancelSleep() } label: { Text("إلغاء المؤقت").frame(maxWidth: .infinity, minHeight: 36) }
            .buttonStyle(.glass).accessibilityIdentifier("cancelSleep")
    }

    private func start(_ action: () -> Void) {
        action()
        dismiss()
    }
}

/// Turn the ring to pick any length up to two hours.
private struct SleepDial: View {
    @Binding var minutes: Int
    private let most = 120

    var body: some View {
        GeometryReader { box in
            let side = min(box.size.width, box.size.height)
            let share = Double(minutes) / Double(most)
            ZStack {
                Circle().stroke(.primary.opacity(0.1), lineWidth: 22).padding(11)
                Circle().trim(from: 0, to: share).stroke(.orange.gradient, style: StrokeStyle(lineWidth: 22, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(11)
                Circle().fill(.white).frame(width: 34).shadow(radius: 4, y: 2)
                    .offset(y: -(side / 2 - 11)).rotationEffect(.degrees(share * 360))
                VStack(spacing: 0) {
                    Text("\(minutes)").font(.system(size: 58, weight: .semibold)).monospacedDigit().contentTransition(.numericText(value: Double(minutes)))
                    Text("دقيقة").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .contentShape(.circle)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let x = drag.location.x - side / 2, y = drag.location.y - side / 2
                guard x * x + y * y > 900 else { return }
                var turn = atan2(x, -y) / (2 * .pi)
                if turn < 0 { turn += 1 }
                let picked = min(most, max(5, Int((turn * Double(most) / 5).rounded()) * 5))
                // Passing the top must not jump between the shortest and the longest time.
                if abs(picked - minutes) < most / 2 { minutes = picked }
            })
        }
        .environment(\.layoutDirection, .leftToRight)
        .sensoryFeedback(.selection, trigger: minutes)
        .accessibilityElement()
        .accessibilityLabel("مدة المؤقت")
        .accessibilityValue(Format.minutes(minutes))
        .accessibilityAdjustableAction { minutes = min(most, max(5, minutes + ($0 == .increment ? 5 : -5))) }
    }
}

struct SpeedPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var settings = model.settings
        NavigationStack {
            VStack(spacing: 22) {
                Text(Format.speed(player.speed)).font(.system(size: 52, weight: .semibold)).monospacedDigit().contentTransition(.numericText(value: player.speed))
                HStack(spacing: 14) {
                    Button("أبطأ", systemImage: "minus") { change(to: player.speed - 0.05) }
                    Slider(value: Binding { player.speed } set: { player.setSpeed($0) }, in: 0.5...player.maxSpeed, step: 0.05) { Text("السرعة") }
                    Button("أسرع", systemImage: "plus") { change(to: player.speed + 0.05) }
                }
                .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle)
                .environment(\.layoutDirection, .leftToRight)
                HStack(spacing: 8) {
                    ForEach([1, 1.25, 1.5, 1.75, 2], id: \.self) { value in
                        Button { change(to: value) } label: { Text(Format.speed(value)).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 32) }
                            .buttonStyle(.glass).tint(abs(player.speed - value) < 0.01 ? .orange : nil)
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
                if player.item?.isYouTube != true {
                    Toggle(isOn: $settings.voiceBoost) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("تعزيز الصوت")
                            Text("للتسجيلات الخافتة").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .onChange(of: settings.voiceBoost) { model.applyVoiceBoost() }
                }
                Text(scope).font(.footnote).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20).padding(.top, 8)
            .navigationTitle("السرعة").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق", systemImage: "xmark") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }

    private var scope: String {
        guard let name = player.item?.collection, !name.isEmpty else { return "تُحفظ السرعة للمقاطع التي بلا مجلد." }
        return "تُحفظ السرعة لكل مقاطع «\(name)»."
    }

    private func change(to value: Double) { withAnimation(.snappy) { player.setSpeed(value) } }
}

/// What comes next, the chapters and the bookmarks.
struct ListsPanel: View {
    enum Page: String, CaseIterable { case queue = "الانتظار", chapters = "الفصول", bookmarks = "العلامات" }

    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var page = Page.queue
    @State private var edited: Bookmark?
    @State private var note = ""

    var body: some View {
        NavigationStack {
            List {
                switch page {
                case .queue: queue
                case .chapters: chapters
                case .bookmarks: marks
                }
            }
            .listStyle(.plain).scrollContentBackground(.hidden)
            .overlay { if let empty { ContentUnavailableView(empty.0, systemImage: empty.1, description: Text(empty.2)) } }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إغلاق", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .principal) {
                    Picker("القائمة", selection: $page) { ForEach(Page.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented).frame(width: 250)
                }
            }
            .alert("ملاحظة على العلامة", isPresented: Binding { edited != nil } set: { if !$0 { edited = nil } }) {
                TextField("ملاحظة", text: $note)
                Button("حفظ") { save() }
                Button("إلغاء", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { if player.queue.isEmpty, player.item?.chapters.isEmpty == false { page = .chapters } }
    }

    private var empty: (String, String, String)? {
        switch page {
        case .queue where player.queue.isEmpty: ("لا شيء في الانتظار", "text.append", "من قائمة أي مقطع، اختر «إضافة إلى الانتظار».")
        case .chapters where player.item?.chapters.isEmpty != false: ("لا فصول في هذا المقطع", "list.number", "تظهر الفصول عندما يحتوي الملف أو وصف الحلقة عليها.")
        case .bookmarks where player.item?.bookmarks.isEmpty != false: ("لا علامات بعد", "bookmark", "اضغط زر العلامة في المشغّل لحفظ اللحظة التي تسمعها.")
        default: nil
        }
    }

    private var queue: some View {
        ForEach(player.queue) { item in
            Button { player.playFromQueue(item.id) } label: {
                HStack(spacing: 12) {
                    Cover(item, corner: 8).frame(width: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).lineLimit(1)
                        Text(item.author).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .listRowBackground(Color.clear)
        }
        .onDelete { player.removeFromQueue(at: $0) }
        .onMove { player.moveQueue(from: $0, to: $1) }
    }

    private var chapters: some View {
        ForEach(player.item?.chapters ?? []) { chapter in
            Button { player.seek(to: chapter.start) } label: {
                HStack {
                    Text(chapter.title).fontWeight(chapter == player.chapter ? .bold : .regular)
                    Spacer()
                    if chapter == player.chapter { PlayingMark(isPlaying: player.isPlaying) }
                    Text(Format.clock(chapter.start)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .listRowBackground(Color.clear)
        }
    }

    private var marks: some View {
        ForEach(player.item?.bookmarks ?? []) { mark in
            HStack {
                Button { player.seek(to: mark.time) } label: {
                    HStack {
                        Image(systemName: "bookmark.fill").foregroundStyle(.orange)
                        Text(mark.note.isEmpty ? player.item?.chapter(at: mark.time)?.title ?? "علامة" : mark.note).lineLimit(2)
                        Spacer()
                        Text(Format.clock(mark.time)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .contentShape(.rect)
                }
                Button("كتابة ملاحظة", systemImage: "pencil") { note = mark.note; edited = mark }.labelStyle(.iconOnly).foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless).foregroundStyle(.primary)
            .swipeActions { Button("حذف", systemImage: "trash", role: .destructive) { change { $0.removeAll { $0.id == mark.id } } } }
            .listRowBackground(Color.clear)
        }
    }

    private func save() {
        guard let edited else { return }
        change { marks in if let index = marks.firstIndex(where: { $0.id == edited.id }) { marks[index].note = note } }
        self.edited = nil
    }

    private func change(_ edit: (inout [Bookmark]) -> Void) {
        guard let id = player.currentID else { return }
        library.update(id) { edit(&$0.bookmarks) }
    }
}
