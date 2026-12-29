import AVFoundation
import Testing
@testable import MyPod

@MainActor
private final class FakeEngine: PlaybackEngine {
    var onEvent: ((EngineEvent) -> Void)?
    var maxSpeed = 3.0
    var requests: [EngineRequest] = []
    var calls: [String] = []
    var volume: Float = 1
    func load(_ request: EngineRequest) { requests.append(request) }
    func play() { calls.append("play") }
    func pause() { calls.append("pause") }
    func seek(to time: Double) { calls.append("seek \(Int(time))") }
    func setSpeed(_ speed: Double) { calls.append("speed \(speed)") }
    func setVolume(_ volume: Float) { self.volume = volume }
    func unload() { calls.append("unload") }
}

@MainActor
struct PlayerTests {
    private let audio = FakeEngine()
    private let library: Library, player: Player, settings: AppSettings
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        library = Library(folder: folder)
        settings = AppSettings(store: UserDefaults(suiteName: UUID().uuidString)!)
        player = Player(library: library, settings: settings, engine: audio)
    }

    private func item(_ name: String, _ mode: ListenMode = .podcast, position: Double = 0) -> MediaItem {
        MediaItem(id: name, title: name, source: .file(path: "\(name).mp3"), mode: mode, duration: 600, position: position)
    }

    @Test func podcastsResumeAndMusicStartsOver() {
        player.play(item("a", position: 120))
        #expect(audio.requests.last?.start == 120)
        player.play(item("m", .music, position: 120))
        #expect(audio.requests.last?.start == 0)
        #expect(audio.requests.last?.isMusic == true)
    }

    @Test func remembersWhereItStopped() {
        player.play(item("a"))
        audio.onEvent?(.time(42))
        player.pause()
        #expect(library.items["a"]?.position == 42)
        #expect(!player.isPlaying)
        // A new launch reads the same place back.
        let again = Library(folder: folder)
        #expect(again.items["a"]?.position == 42)
        #expect(again.currentID == "a")
        let restored = Player(library: again, settings: settings, engine: FakeEngine())
        #expect(restored.position == 42)
        #expect(!restored.isPlaying)
    }

    @Test func movesOnToTheNextOne() {
        let list = [item("a"), item("b"), item("c")]
        player.play(list[0], in: list)
        #expect(player.upNext == ["b", "c"])
        audio.onEvent?(.ended)
        #expect(player.currentID == "b")
        #expect(player.isPlaying)
        #expect(library.items["a"]?.isFinished == true)
        player.next()
        audio.onEvent?(.ended)
        #expect(player.currentID == "c")
        #expect(!player.isPlaying)
    }

    @Test func aPlaylistGoesOn() {
        settings.playsNext = false
        let list = [item("a"), item("m", .music), item("b")]
        player.play(list[0], in: list)
        #expect(player.upNext == [])
        // The first one plays already, and is now played as part of a playlist.
        player.play(list[0], in: list, isPlaylist: true)
        #expect(audio.requests.count == 1)
        #expect(player.upNext == ["m", "b"])
        audio.onEvent?(.ended)
        audio.onEvent?(.ended)
        #expect(player.currentID == "b")
        #expect(player.isPlaying)
    }

    /// Their buttons only show with music, so a lecture must not be stuck with them.
    @Test func shuffleAndRepeatAreForMusic() {
        let songs = (0..<20).map { item("m\($0)", .music) }, talks = (0..<20).map { item("t\($0)") }
        player.setShuffled(true)
        player.repeatMode = .one
        player.play(songs[0], in: songs)
        #expect(player.upNext.count == 19)
        #expect(player.upNext != songs.dropFirst().map(\.id))
        audio.onEvent?(.ended)
        #expect(player.currentID == "m0")
        player.play(talks[0], in: talks)
        #expect(player.upNext == talks.dropFirst().map(\.id))
        audio.onEvent?(.ended)
        #expect(player.currentID == "t1")
    }

    @Test func queueOrder() {
        player.play(item("a"))
        player.addToQueue([item("b"), item("c")])
        player.playNext([item("d")])
        player.playNext([item("c")])
        #expect(player.upNext == ["c", "d", "b"])
        player.playFromQueue("d")
        #expect(player.currentID == "d")
        #expect(player.upNext == ["b"])
        player.previous()
        #expect(player.currentID == "a")
    }

    @Test func queueingSeveral() {
        let files = ["a", "b", "c"].map { item($0) }
        player.playNext(files)
        #expect(player.currentID == "a")
        #expect(!player.isPlaying, "it waits for the play button")
        #expect(player.upNext == ["b", "c"])
        player.addToQueue([item("d")])
        player.playNext([files[2], item("e")])
        #expect(player.upNext == ["c", "e", "b", "d"])
    }

    @Test func goesOnWhenItsFileMoves() {
        let list = [item("a"), item("b"), item("c")]
        player.play(list[0], in: list)
        player.next()
        audio.onEvent?(.time(42))
        player.startSleep(minutes: 10)
        var moved: [String: MediaItem] = [:]
        for file in library.files() { moved[file.id] = file.moved(to: "s/\(file.title).mp3", in: "s") }
        library.replace(moved)
        player.filesMoved(moved.mapValues(\.id))
        let ids = ["a", "b", "c"].map { MediaItem.fileID("s/\($0).mp3") }
        #expect(player.currentID == ids[1])
        #expect(player.upNext == [ids[2]])
        #expect(player.isPlaying)
        #expect(player.sleep.itemID == ids[1])
        #expect(audio.requests.last?.url.path.hasSuffix("s/b.mp3") == true)
        #expect(audio.requests.last?.start == 42)
        #expect(library.currentID == ids[1])
        // Files that do not play leave the sound alone.
        let count = audio.requests.count
        player.filesMoved([ids[2]: "x"])
        #expect(audio.requests.count == count)
    }

    @Test func speedIsKeptPerFolder() {
        var first = item("a"), second = item("b"), other = item("c")
        first.collection = "s"; second.collection = "s"; other.collection = "t"
        player.play(first)
        player.setSpeed(1.5)
        player.play(second)
        #expect(player.speed == 1.5)
        player.play(other)
        #expect(player.speed == 1)
    }

    @Test func sleepTimerPausesAndRemembers() async throws {
        player.play(item("a", position: 100))
        player.startSleep(minutes: 1.0 / 60)
        audio.onEvent?(.time(103))
        try await Task.sleep(for: .seconds(2.2))
        #expect(!player.isPlaying)
        #expect(!player.sleep.isActive)
        #expect(audio.calls.contains("pause"))
        #expect(audio.volume == 1, "the next listening starts at full volume")
        #expect(library.sleepRecord?.startPosition == 100)
        #expect(library.sleepRecord?.stopPosition == 103)
    }

    @Test func sleepAtTheEndStopsTheQueue() {
        let list = [item("a"), item("b")]
        player.play(list[0], in: list)
        player.startSleepAtItemEnd()
        audio.onEvent?(.ended)
        #expect(player.currentID == "a")
        #expect(!player.isPlaying)
        #expect(!player.sleep.isActive)
    }

    @Test func aFailureCanBeTriedAgain() {
        player.play(item("a", position: 50))
        audio.onEvent?(.failed("x"))
        #expect(player.problem == "x")
        player.toggle()
        #expect(audio.requests.count == 2)
        #expect(audio.requests.last?.start == 50)
        #expect(player.problem == nil)
    }

    /// The engine is still finishing its work when a file ends or fails.
    @Test func ignoresLateNews() {
        player.play(item("a", position: 50))
        audio.onEvent?(.failed("x"))
        audio.onEvent?(.time(300))
        audio.onEvent?(.playing(true))
        #expect(player.position == 50)
        #expect(!player.isPlaying)
    }

    @Test func deletingWhatPlays() {
        player.play(item("a"))
        player.itemWillBeDeleted("a")
        library.forget("a")
        #expect(player.item == nil)
    }
}

@MainActor
struct SleepTimerTests {
    @Test func countsOnlyWhilePlaying() {
        let timer = SleepTimer()
        timer.start(minutes: 10, itemID: "a", at: 0)
        #expect(timer.tick(elapsed: 60, isPlaying: false, position: 0) == .none)
        #expect(timer.remaining == 600)
        #expect(timer.tick(elapsed: 60, isPlaying: true, position: 0) == .volume(1))
        #expect(timer.remaining == 540)
        timer.extend(minutes: 10)
        #expect(timer.remaining == 1140)
    }

    @Test func fadesThenStops() {
        let timer = SleepTimer()
        timer.start(minutes: 1, itemID: "a", at: 0)
        _ = timer.tick(elapsed: 45, isPlaying: true, position: 0)
        #expect(timer.volume == 0.25)
        #expect(timer.isInLastMinute)
        #expect(timer.tick(elapsed: 20, isPlaying: true, position: 0) == .stop)
        timer.fades = false
        timer.start(minutes: 0.1, itemID: "a", at: 0)
        #expect(timer.volume == 1)
    }

    @Test func stopsAtTheChapterEnd() {
        let timer = SleepTimer()
        timer.startEndOfChapter(100, itemID: "a", at: 0)
        #expect(timer.tick(elapsed: 1, isPlaying: true, position: 99) == .none)
        #expect(timer.tick(elapsed: 1, isPlaying: true, position: 99.8) == .stop)
        timer.moveChapterEnd(to: 300)
        #expect(timer.tick(elapsed: 1, isPlaying: true, position: 150) == .none)
    }
}

/// Real files through the real engine.
@MainActor
struct SoundTests {
    private func toneFile(seconds: Double, level: Double = 0.05) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".wav")
        try Tone.wav(seconds: seconds, level: level).write(to: url)
        return url
    }

    @Test func playsFromTheSavedPlaceToTheEnd() async throws {
        let engine = AudioEngine()
        var events: [EngineEvent] = []
        engine.onEvent = { events.append($0) }
        engine.load(EngineRequest(url: try toneFile(seconds: 20), start: 14, speed: 2))
        // A simulator that just started can take many seconds to begin its first sound.
        for _ in 0..<400 where !events.contains(.ended) { try await Task.sleep(for: .milliseconds(100)) }
        #expect(events.contains(.playing(true)))
        #expect(events.contains(.ended))
        #expect(events.contains { if case .duration(let length) = $0 { abs(length - 20) < 0.1 } else { false } })
        let times = events.compactMap { if case .time(let time) = $0 { time } else { nil } }
        #expect((times.first ?? 0) >= 13.9, "must not report the start of the file before the jump")
    }

    @Test func explainsABrokenFile() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mp3")
        try Data("not audio at all".utf8).write(to: url)
        let engine = AudioEngine()
        var message: String?
        engine.onEvent = { if case .failed(let text) = $0 { message = text } }
        engine.load(EngineRequest(url: url))
        for _ in 0..<50 where message == nil { try await Task.sleep(for: .milliseconds(100)) }
        #expect(message != nil)
    }

    @Test func voiceBoostRaisesQuietSound() async throws {
        let url = try toneFile(seconds: 2)
        VoiceBoost.gain = 1
        let plain = try await loudness(of: url)
        VoiceBoost.gain = VoiceBoost.boosted
        let boosted = try await loudness(of: url)
        VoiceBoost.gain = 1
        #expect(abs(boosted / plain - VoiceBoost.boosted) < 0.1)
        #expect(VoiceBoost.shape(1, gain: 2.4) < 1)
        #expect(VoiceBoost.shape(-1, gain: 2.4) > -1)
    }

    private func loudness(of url: URL) async throws -> Float {
        let asset = AVURLAsset(url: url)
        let track = try #require(try await asset.loadTracks(withMediaType: .audio).first)
        let output = AVAssetReaderAudioMixOutput(audioTracks: [track], audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true, AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
        ])
        output.audioMix = try #require(VoiceBoost.mix(for: track))
        let reader = try AVAssetReader(asset: asset)
        reader.add(output)
        #expect(reader.startReading())
        var peak: Float = 0
        while let buffer = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(buffer) {
            var samples = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: samples.count * 4, destination: &samples)
            peak = max(peak, samples.map(abs).max() ?? 0)
        }
        return peak
    }
}

@MainActor
struct LibraryTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    init() throws { try FileManager.default.createDirectory(at: folder.appending(path: "docs"), withIntermediateDirectories: true) }

    @Test func bringsInAFolderOnce() async throws {
        let source = folder.appending(path: "محاضرات")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        for name in ["10 عاشرة.wav", "2 ثانية.wav"] { try Tone.wav(seconds: 3).write(to: source.appending(path: name)) }
        try Data("x".utf8).write(to: source.appending(path: "notes.txt"))
        let library = Library(folder: folder)
        let files = FileLibrary(library: library, root: folder.appending(path: "docs"))
        #expect(try await files.add([source], as: .podcast).count == 2)
        #expect(library.files().map(\.title) == ["2 ثانية", "10 عاشرة"])
        #expect(library.files().allSatisfy { $0.collection == "محاضرات" && abs($0.duration - 3) < 0.1 })

        let first = library.files()[0]
        library.update(first.id) { $0.position = 2 }
        try await files.add([source], as: .podcast)
        #expect(library.files().count == 2)
        #expect(library.items[first.id]?.position == 2)

        files.delete(first)
        await files.rescan()
        #expect(library.files().map(\.title) == ["10 عاشرة"])
        await #expect(throws: Failure.self) { try await files.add([source.appending(path: "notes.txt")], as: .podcast) }
    }

    @Test func putsFilesPickedTogetherInOneFolder() async throws {
        let names = ["01 - نظرية التطور _ 1- المقدمة.wav", "02 - نظرية التطور _ 2- التجربة.wav", "ملاحظات.txt"]
        let urls = names.map { folder.appending(path: $0) }
        for url in urls { try Tone.wav(seconds: 1).write(to: url) }
        let library = Library(folder: folder)
        let files = FileLibrary(library: library, root: folder.appending(path: "docs"))
        let added = try await files.add(urls, as: .podcast, moving: true)
        #expect(added.count == 2)
        #expect(added.failed == 1)
        #expect(library.files().map(\.collection) == ["نظرية التطور", "نظرية التطور"])
        #expect(urls.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) }, "the copies made for the app must not stay behind")
        // Music keeps to its albums.
        for url in urls { try Tone.wav(seconds: 1).write(to: url) }
        try await files.add(urls, as: .music, moving: true)
        #expect(library.files(.music).map(\.collection) == ["", ""])
    }

    @Test(arguments: [
        (["01 - نظرية التطور _ 1- الطوفان.m4a", "02 - نظرية التطور _ 2- التطور.m4a", "10 - نظرية التطور _ 10- الريش.m4a"], "نظرية التطور"),
        (["محاضرة 11.mp3", "محاضرة 12.mp3"], "محاضرة"),
        (["كتاب الأيام.mp3", "كتاب الأيتام.mp3"], "كتاب"),
        (["Chapter1.mp3", "Chapter2.mp3"], "Chapter"),
        (["مقابلة.mp3", "خطبة.mp3"], nil),
        (["محاضرة 11.mp3"], nil),
        (["1.mp3", "2.mp3"], nil),
    ] as [([String], String?)])
    func namesAFolder(files: [String], name: String?) {
        #expect(FileLibrary.sharedName(of: files) == name)
    }

    @Test func playlists() throws {
        let library = Library(folder: folder)
        let files = ["a", "b", "c"].map { MediaItem(id: $0, title: $0, source: .file(path: $0 + ".mp3")) }
        files.forEach { library.put($0) }
        let list = Playlist(name: "قبل النوم")
        library.put(list)
        library.add([files[2], files[0]], to: list.id)
        library.add(files, to: list.id)
        #expect(library.playlist(list.id)?.items == ["c", "a", "b"], "a file is in a playlist once")
        library.update(list.id) { $0.items.move(fromOffsets: [2], toOffset: 0); $0.name = "للطريق" }
        library.forget("a")
        library.put(Playlist(name: "أخرى"))
        library.saveNow()

        let again = Library(folder: folder)
        #expect(again.playlists.map(\.name) == ["أخرى", "للطريق"])
        #expect(again.items(in: again.playlists[1]).map(\.id) == ["b", "c"])
        again.deletePlaylist(list.id)
        #expect(Library(folder: folder).playlists.map(\.name) == ["أخرى"])
        #expect(again.items.count == 2, "the files of a playlist stay")
    }

    /// What version 1.0 saved, with a file, a downloaded episode, another episode and a video.
    @Test func keepsTheFilesOfTheFirstVersion() async throws {
        let docs = folder.appending(path: "docs"), downloads = folder.appending(path: "Downloads")
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        try Tone.wav(seconds: 1).write(to: docs.appending(path: "خطبة.wav"))
        try Tone.wav(seconds: 1).write(to: downloads.appending(path: "ab12.wav"))
        try Data("[]".utf8).write(to: folder.appending(path: "shows.json"))
        let mine = MediaItem.fileID("خطبة.wav")
        func saved(_ id: String, _ title: String, _ more: String) -> String {
            """
            "\(id)":{"id":"\(id)","title":"\(title)","author":"","mode":"podcast","duration":600,"position":42.5,"isFinished":false,
            "addedAt":820000000.25,"summary":"","chapters":[],"bookmarks":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","time":7,"note":"مهم","createdAt":820000000}],\(more)}
            """
        }
        let items = [
            saved(mine, "خطبة", #""collection":"","source":{"file":{"path":"خطبة.wav"}}"#),
            saved("ep:1", "حلقة 1/2", ##""collection":"فنجان","showID":"f","download":"ab12.wav","artwork":{"remote":{"_0":"https://a.example/a.jpg"}},"source":{"stream":{"url":"https://a.example/1.wav"}}"##),
            saved("ep:2", "حلقة 3", #""collection":"فنجان","showID":"f","source":{"stream":{"url":"https://a.example/2.wav"}}"#),
            saved("yt:x", "فيديو", #""collection":"","source":{"youtube":{"videoID":"x"}}"#),
        ]
        try Data(#"{"items":{\#(items.joined(separator: ","))},"speeds":{"فنجان":1.5},"upNext":["ep:2"],"currentID":"yt:x","listening":{"2026-12-28":60}}"#.utf8)
            .write(to: folder.appending(path: "library.json"))

        OldVersion.clean(folder, movingInto: docs)
        let library = Library(folder: folder)
        #expect(library.files().map(\.path) == ["فنجان/حلقة 1-2.wav", "خطبة.wav"].sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        #expect(library.files().allSatisfy { $0.position == 42.5 && $0.bookmarks.first?.note == "مهم" })
        #expect(library.listened(lastDays: 1, before: Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 28))!) == 60)
        // The files are where the library says, so a look through the folder changes nothing.
        await FileLibrary(library: library, root: docs).rescan()
        #expect(library.files().count == 2)
        #expect(library.files().allSatisfy { $0.position == 42.5 })
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(Set(left) == ["docs", "library.json"])
    }

    @Test func readsTheSignature() {
        func profile(_ id: String) -> Data {
            Data([0x30, 0x82, 0xFF]) + Data("""
            <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>Entitlements</key><dict>
            <key>application-identifier</key><string>\(id)</string></dict></dict></plist>
            """.utf8) + Data([0xA0, 0x82, 0x00])
        }
        #expect(Signature.identifier(in: profile("ABCDE12345.com.zainmu.mypod")) == "com.zainmu.mypod")
        #expect(Signature.identifier(in: profile("ABCDE12345.*")) == "*")
        #expect(Signature.identifier(in: Data("nothing".utf8)) == nil)
    }

    @Test func keepsAFileItCannotRead() throws {
        try Data("{broken".utf8).write(to: folder.appending(path: "library.json"))
        let library = Library(folder: folder)
        #expect(library.items.isEmpty)
        library.saveNow()
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.contains { $0.contains("unreadable") })
    }

    @Test func movesFilesBetweenFolders() async throws {
        let docs = folder.appending(path: "docs")
        for path in ["أ/01.wav", "أ/02.wav", "كتب/ب/01.wav", "مفرد.wav"] {
            let url = docs.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Tone.wav(seconds: 1).write(to: url)
        }
        let library = Library(folder: folder)
        let files = FileLibrary(library: library, root: docs)
        var told: [String: String] = [:]
        files.didMove = { told = $0 }
        await files.rescan()
        func item(_ path: String) throws -> MediaItem { try #require(library.items[MediaItem.fileID(path)], "\(path) is missing") }
        let first = try item("أ/01.wav"), second = try item("أ/02.wav"), single = try item("مفرد.wav")
        library.update(first.id) { $0.position = 30; $0.bookmarks = [Bookmark(time: 7)] }
        library.setSpeed(1.5, for: first)
        library.sleepRecord = SleepRecord(itemID: first.id, startPosition: 1, stopPosition: 2, date: .now)
        let list = Playlist(name: "قائمة", items: [single.id, first.id, second.id])
        library.put(list)

        // Another file has this name and size in that folder, which is inside another. Both stay.
        #expect(await files.move([first, single], to: "ب") == 0)
        let moved = try item("كتب/ب/01 2.wav")
        #expect(moved.position == 30 && moved.bookmarks.count == 1 && moved.collection == "ب")
        #expect(library.speed(for: moved) == 1.5)
        #expect(library.sleepRecord?.itemID == moved.id)
        #expect(told[first.id] == moved.id)
        let other = try item("كتب/ب/مفرد.wav")
        #expect(library.playlist(list.id)?.items == [other.id, moved.id, second.id])

        // The last file of a folder takes the folder with it. A name cannot hold a slash.
        #expect(await files.move([second], to: "ج/د") == 0)
        #expect(!FileManager.default.fileExists(atPath: docs.appending(path: "أ").path))
        #expect(try await files.move([item("ج-د/02.wav")], to: "") == 0)
        #expect(try item("02.wav").collection == "")

        // A file that is gone cannot be moved, and holds up no other.
        try FileManager.default.removeItem(at: docs.appending(path: "02.wav"))
        #expect(try await files.move([item("02.wav"), moved], to: "هـ") == 1)
        _ = try item("هـ/01 2.wav")

        // Everything is where the library says, also after a new start.
        await files.rescan()
        #expect(library.files().map(\.path).sorted() == ["كتب/ب/01.wav", "كتب/ب/مفرد.wav", "هـ/01 2.wav"].sorted())
        #expect(Library(folder: folder).items[MediaItem.fileID("هـ/01 2.wav")]?.position == 30)
    }

    @Test func fileNames() {
        #expect("نظرية/التطور: 1.".fileName == "نظرية-التطور- 1-")
        #expect("  ".fileName == nil)
        #expect("Inbox".fileName != "Inbox")
    }
}
