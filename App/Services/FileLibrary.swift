import AVFoundation
import Observation
import UniformTypeIdentifiers

/// Brings the user's own files in. Everything lives in the Documents folder, so files
/// dropped there from the Files app or a computer show up as well.
@MainActor @Observable
final class FileLibrary {
    private(set) var isWorking = false
    /// Told the old and new ids of files that went to another folder.
    @ObservationIgnored var didMove: ([String: String]) -> Void = { _ in }
    @ObservationIgnored private let library: Library
    @ObservationIgnored private let root: URL

    nonisolated static let kinds: Set<String> = ["mp3", "m4a", "m4b", "aac", "wav", "aif", "aiff", "aifc", "caf", "flac", "ac3", "amr", "mp4", "m4v", "mov"]

    init(library: Library, root: URL = Folders.documents) {
        self.library = library
        self.root = root
    }

    /// Copies files and folders in, or moves them when they are copies made for this app.
    /// Returns how many audio files were added and how many could not be.
    @discardableResult
    func add(_ urls: [URL], as mode: ListenMode, moving: Bool = false) async throws -> (count: Int, failed: Int) {
        // One at a time, so that a look through the folder never meets a file that is still being copied.
        while isWorking { try await Task.sleep(for: .milliseconds(50)) }
        isWorking = true
        defer { isWorking = false }
        let root = root
        let result = await Task.detached { Self.bringIn(urls, into: root, grouped: mode == .podcast, moving: moving) }.value
        guard !result.paths.isEmpty else {
            throw result.problem ?? Failure("لم أجد ملفات صوت مدعومة. الصيغ المدعومة: mp3 وm4a وm4b وwav وflac وmp4 وغيرها.")
        }
        await register(result.paths, as: mode)
        return (result.paths.count, result.failed)
    }

    /// Finds files that appeared in the folder or left it since the last look.
    func rescan() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        let root = root
        // A folder that cannot be read is not an empty one: forgetting its files would lose their progress.
        guard (try? FileManager.default.contentsOfDirectory(atPath: root.path)) != nil else { return }
        let paths = await Task.detached { Self.audioPaths(in: root) }.value
        let present = Set(paths.map(MediaItem.fileID))
        for item in library.files() where !present.contains(item.id) { library.forget(item.id) }
        await register(paths.filter { library.items[MediaItem.fileID($0)] == nil }, as: .podcast)
    }

    func delete(_ item: MediaItem) {
        try? FileManager.default.removeItem(at: root.appending(path: item.path))
        if case .stored(let name) = item.artwork, !library.items.values.contains(where: { $0.id != item.id && $0.artwork == item.artwork }) {
            try? FileManager.default.removeItem(at: Folders.artwork.appending(path: name))
        }
        library.forget(item.id)
        removeEmptyFolder(of: item.path)
    }

    /// Puts files in a folder, or outside all folders when it has no name. They keep their progress and
    /// their places in playlists. Returns how many could not be moved.
    func move(_ files: [MediaItem], to folder: String) async -> Int {
        while isWorking { try? await Task.sleep(for: .milliseconds(50)) }
        isWorking = true
        defer { isWorking = false }
        // The folder can be inside another one.
        let parents = library.files().map { ($0.path as NSString).deletingLastPathComponent }
        let place = parents.first { !folder.isEmpty && ($0 as NSString).lastPathComponent == folder } ?? folder.fileName
        var moved: [String: MediaItem] = [:], failed = 0
        for file in files {
            guard let item = library.items[file.id] else { continue }
            var path = (place.map { $0 + "/" } ?? "") + (item.path as NSString).lastPathComponent
            if path != item.path {
                do {
                    path = try Self.place(root.appending(path: item.path), at: path, in: root, moving: true, merging: false)
                    removeEmptyFolder(of: item.path)
                } catch {
                    failed += 1
                    continue
                }
            }
            moved[item.id] = item.moved(to: path, in: folder)
        }
        library.replace(moved)
        didMove(moved.mapValues(\.id))
        return failed
    }

    private func removeEmptyFolder(of path: String) {
        guard let slash = path.lastIndex(of: "/") else { return }
        let folder = root.appending(path: String(path[..<slash]))
        if (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.isEmpty == true { try? FileManager.default.removeItem(at: folder) }
    }

    private func register(_ paths: [String], as mode: ListenMode) async {
        for path in paths {
            let id = MediaItem.fileID(path)
            let parts = path.split(separator: "/").map(String.init)
            var item = library.items[id] ?? MediaItem(id: id, title: (parts.last! as NSString).deletingPathExtension, source: .file(path: path))
            item.mode = mode
            item.collection = parts.count > 1 ? parts[parts.count - 2] : ""
            library.put(item)
            // Show the file at once; its tags follow.
            let details = await FileDetails.read(root.appending(path: path))
            let artwork = details.cover.flatMap(Self.store)
            library.update(id) {
                if let title = details.title { $0.title = title }
                $0.author = details.author ?? $0.author
                if $0.collection.isEmpty { $0.collection = details.album ?? "" }
                $0.duration = details.duration
                $0.chapters = details.chapters
                if let artwork { $0.artwork = .stored(artwork) }
            }
        }
    }

    private static func store(_ cover: Data) -> String? {
        // Files of one album share a cover, so they share the stored picture too.
        let name = cover.base64EncodedString().fingerprint + ".jpg"
        let file = Folders.artwork.appending(path: name)
        if FileManager.default.fileExists(atPath: file.path) { return name }
        guard let data = ArtworkStore.shrink(cover, to: 1000)?.jpegData(compressionQuality: 0.85) else { return nil }
        return (try? data.write(to: file, options: .atomic)) == nil ? nil : name
    }

    // MARK: Files

    nonisolated static func audioPaths(in root: URL, below folder: String = "") -> [String] {
        let here = folder.isEmpty ? root : root.appending(path: folder)
        let entries = (try? FileManager.default.contentsOfDirectory(at: here, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
        return entries.flatMap { url -> [String] in
            let path = folder.isEmpty ? url.lastPathComponent : folder + "/" + url.lastPathComponent
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                // iOS keeps files opened from other apps here until they are copied.
                return path == "Inbox" ? [] : audioPaths(in: root, below: path)
            }
            return kinds.contains(url.pathExtension.lowercased()) ? [path] : []
        }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// One file that cannot be read does not hold up the others.
    private nonisolated static func bringIn(_ urls: [URL], into root: URL, grouped: Bool, moving: Bool) -> (paths: [String], failed: Int, problem: Error?) {
        // Lectures picked together belong together, as if their folder had been picked.
        let folder = grouped ? sharedName(of: urls.filter { kinds.contains($0.pathExtension.lowercased()) }.map(\.lastPathComponent)) : nil
        var paths: [String] = [], failed = 0, problem: Error?
        for url in urls {
            do {
                let added = try copy(url, into: root, folder: folder, moving: moving)
                paths += added
                if added.isEmpty { failed += 1 }
            } catch {
                failed += 1
                problem = problem ?? error
            }
            if moving, isTemporary(url) { try? FileManager.default.removeItem(at: url) }
        }
        return (paths, failed, problem)
    }

    private nonisolated static func isTemporary(_ url: URL) -> Bool {
        let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().pathComponents
        return url.resolvingSymlinksInPath().pathComponents.starts(with: folder)
    }

    /// What the names of several files have in common after their numbers, such as "نظرية التطور"
    /// for "01 - نظرية التطور _ 1- المقدمة" and "02 - نظرية التطور _ 2- التجربة".
    nonisolated static func sharedName(of files: [String]) -> String? {
        let names = files.map { String(($0 as NSString).deletingPathExtension.drop { !$0.isLetter }) }
        guard names.count > 1, var shared = names.first else { return nil }
        for name in names { shared = shared.commonPrefix(with: name) }
        // Not half a word, nor half a number.
        for isPart in [\Character.isLetter, \Character.isNumber] {
            guard let last = shared.last, last[keyPath: isPart] else { continue }
            let goesOn = names.contains { $0.dropFirst(shared.count).first?[keyPath: isPart] == true }
            if goesOn { while shared.last?[keyPath: isPart] == true { shared.removeLast() } }
        }
        while let last = shared.last, !last.isLetter, !last.isNumber { shared.removeLast() }
        return shared.filter(\.isLetter).count >= 3 ? String(shared.prefix(80)) : nil
    }

    /// Brings in one file, or a folder with everything in it, and returns the new paths.
    nonisolated static func copy(_ url: URL, into root: URL, folder: String? = nil, moving: Bool = false) throws -> [String] {
        let isOpen = url.startAccessingSecurityScopedResource()
        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else {
            throw Failure("لم أستطع قراءة \(url.lastPathComponent). أضفه من زر الإضافة في صفحة مكتبتي.")
        }
        guard isFolder.boolValue else {
            guard kinds.contains(url.pathExtension.lowercased()) else { return [] }
            return [try place(url, at: (folder.map { $0 + "/" } ?? "") + url.lastPathComponent, in: root, moving: moving)]
        }
        return try audioPaths(in: url).map { try place(url.appending(path: $0), at: url.lastPathComponent + "/" + $0, in: root) }
    }

    private nonisolated static func place(_ file: URL, at path: String, in root: URL, moving: Bool = false, merging: Bool = true) throws -> String {
        let manager = FileManager.default
        func size(_ url: URL) -> Int? { try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize }
        let name = path as NSString
        var target = path
        var number = 2
        while manager.fileExists(atPath: root.appending(path: target).path) {
            // The same file again: keep the copy that is there, with its progress.
            if merging, size(root.appending(path: target)) == size(file) { return target }
            target = "\(name.deletingPathExtension) \(number).\(name.pathExtension)"
            number += 1
        }
        let destination = root.appending(path: target)
        try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if moving {
            try manager.moveItem(at: file, to: destination)
            return target
        }
        // Waits for a file that iCloud Drive still has to download.
        var waiting: NSError?
        var copying: Error?
        NSFileCoordinator().coordinate(readingItemAt: file, error: &waiting) { ready in
            do { try manager.copyItem(at: ready, to: destination) } catch { copying = error }
        }
        if let problem = waiting ?? copying {
            try? manager.removeItem(at: destination)
            throw problem
        }
        return target
    }
}

/// What a file says about itself.
struct FileDetails {
    var title: String?
    var author: String?
    var album: String?
    var duration = 0.0
    var chapters: [Chapter] = []
    var cover: Data?

    static func read(_ url: URL) async -> FileDetails {
        var details = FileDetails()
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        if let length = try? await asset.load(.duration).seconds, length.isFinite { details.duration = length }
        for tag in (try? await asset.load(.commonMetadata)) ?? [] {
            switch tag.commonKey {
            case .commonKeyTitle: details.title = await text(tag)
            case .commonKeyArtist: details.author = await text(tag)
            case .commonKeyAlbumName: details.album = await text(tag)
            case .commonKeyArtwork: details.cover = try? await tag.load(.dataValue)
            default: break
            }
        }
        let languages = Locale.preferredLanguages + ["ar", "en", "und"]
        for (index, group) in ((try? await asset.loadChapterMetadataGroups(bestMatchingPreferredLanguages: languages)) ?? []).enumerated() {
            var title: String?
            for tag in group.items where tag.commonKey == .commonKeyTitle { title = await text(tag) }
            details.chapters.append(Chapter(title: title ?? "الفصل \(index + 1)", start: group.timeRange.start.seconds))
        }
        if details.chapters.count < 2 { details.chapters = [] }
        return details
    }

    private static func text(_ tag: AVMetadataItem) async -> String? {
        guard let text = try? await tag.load(.stringValue) else { return nil }
        let clean = ArabicText.repair(text).trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }
}
