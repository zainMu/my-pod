#if DEBUG
import Foundation

/// Sample content for screenshots and tests, turned on by launch arguments. Not part of the released app.
@MainActor
enum Demo {
    private static let arguments = ProcessInfo.processInfo.arguments
    /// What follows a launch argument, such as the minutes in `-sleep <minutes>`.
    static func value(_ name: String) -> String? {
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static func prepareIfAsked() {
        guard arguments.contains("-demo") else { return }
        for folder in [Folders.documents, Folders.support] {
            for url in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
                try? FileManager.default.removeItem(at: url)
            }
        }
        try? FileManager.default.createDirectory(at: Folders.artwork, withIntermediateDirectories: true)
        let samples: [(String, Double)] = arguments.contains("-empty") ? [] : [
            ("محاضرات الشبكات/01 مقدمة في الشبكات.wav", 900), ("محاضرات الشبكات/02 طبقات النموذج المرجعي.wav", 780),
            ("محاضرات الشبكات/03 العناوين والتوجيه.wav", 660), ("كتاب الأيام/الفصل الأول.wav", 840), ("كتاب الأيام/الفصل الثاني.wav", 720),
            ("مقابلة عن العمل الحر.wav", 600), ("ملاحظات اجتماع الثلاثاء.wav", 420),
        ]
        for (path, seconds) in samples {
            let url = Folders.documents.appending(path: path)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Tone.wav(seconds: seconds).write(to: url)
        }
    }

    static func run(in model: AppModel) {
        guard arguments.contains("-demo") else { return }
        Task {
            await model.files.rescan()
            func id(_ path: String) -> String { MediaItem.fileID(path) }
            let first = id("محاضرات الشبكات/01 مقدمة في الشبكات.wav")
            for item in model.library.files() where item.collection == "محاضرات الشبكات" { model.library.update(item.id) { $0.author = "د. سامر الخطيب" } }
            for item in model.library.files() where item.collection == "كتاب الأيام" { model.library.update(item.id) { $0.author = "طه حسين" } }
            model.library.update(first) {
                $0.position = 312; $0.lastPlayedAt = .now
                $0.chapters = [Chapter(title: "لماذا نحتاج الشبكات؟", start: 0), Chapter(title: "أنواع الشبكات", start: 260),
                               Chapter(title: "الأجهزة الأساسية", start: 520), Chapter(title: "أسئلة", start: 760)]
                $0.bookmarks = [Bookmark(time: 145, note: "تعريف مهم للامتحان"), Bookmark(time: 401)]
            }
            model.library.update(id("كتاب الأيام/الفصل الأول.wav")) { $0.position = 500; $0.lastPlayedAt = .now.addingTimeInterval(-4000) }
            model.library.update(id("مقابلة عن العمل الحر.wav")) { $0.position = 90; $0.lastPlayedAt = .now.addingTimeInterval(-90000) }
            if !arguments.contains("-empty") {
                let evening = ["كتاب الأيام/الفصل الثاني.wav", "مقابلة عن العمل الحر.wav", "محاضرات الشبكات/02 طبقات النموذج المرجعي.wav"]
                model.library.put(Playlist(name: "قبل النوم", items: evening.map(id)))
            }
            if arguments.contains("-play"), let item = model.library.items[first] {
                model.play(item, in: model.library.files().filter { $0.collection == item.collection })
            }
            if let minutes = value("-sleep").flatMap(Double.init) { model.player.startSleep(minutes: minutes) }
        }
    }
}

/// A soft tone as a WAV file, so tests have something to play.
enum Tone {
    static func wav(seconds: Double, level: Double = 0.05, rate: Int = 8000) -> Data {
        let count = Int(seconds * Double(rate))
        var data = Data(capacity: 44 + count * 2)
        func add<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8)); add(UInt32(36 + count * 2)); data.append(contentsOf: Array("WAVEfmt ".utf8))
        add(UInt32(16)); add(UInt16(1)); add(UInt16(1)); add(UInt32(rate)); add(UInt32(rate * 2)); add(UInt16(2)); add(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); add(UInt32(count * 2))
        // One second of a whole-number frequency repeats without a click.
        let step = 2 * Double.pi * 220 / Double(rate)
        let second: [Int16] = (0..<rate).map { index in
            let wave = sin(Double(index) * step) * level * 32767
            return Int16(wave).littleEndian
        }
        let block = second.withUnsafeBytes { Data($0) }
        for _ in 0..<(count / rate) { data.append(block) }
        data.append(block.prefix((count % rate) * 2))
        return data
    }
}
#endif
