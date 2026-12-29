import Foundation

/// Version 1.0 also had podcasts and YouTube. This leaves only the files in the library it saved:
/// downloaded episodes move to a folder named after their show, and what was online goes.
enum OldVersion {
    static func clean(_ support: URL = Folders.support, movingInto documents: URL = Folders.documents) {
        let manager = FileManager.default
        // Only version 1.0 made this folder.
        let downloads = support.appending(path: "Downloads")
        guard manager.fileExists(atPath: downloads.path) else { return }

        let file = support.appending(path: "library.json")
        if let data = try? Data(contentsOf: file) {
            guard var saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let items = saved["items"] as? [String: [String: Any]] else { return }
            var kept: [String: [String: Any]] = [:]
            for (id, var item) in items {
                if (item["source"] as? [String: Any])?["file"] != nil { kept[id] = item; continue }
                guard let download = item["download"] as? String,
                      let path = move(downloads.appending(path: download), title: item["title"] as? String, show: item["collection"] as? String, into: documents) else { continue }
                item["id"] = MediaItem.fileID(path)
                item["source"] = ["file": ["path": path]]
                item["artwork"] = nil
                kept[MediaItem.fileID(path)] = item
            }
            saved["items"] = kept
            guard let result = try? JSONSerialization.data(withJSONObject: saved), (try? result.write(to: file, options: .atomic)) != nil else { return }
        }
        try? manager.removeItem(at: support.appending(path: "shows.json"))
        try? manager.removeItem(at: downloads)
    }

    private static func move(_ episode: URL, title: String?, show: String?, into documents: URL) -> String? {
        func name(_ text: String?) -> String? {
            let clean = String((text ?? "").map { "/:.".contains($0) ? "-" : $0 }.prefix(60)).trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.isEmpty ? nil : clean
        }
        let folder = name(show) ?? "حلقات"
        var path = folder + "/" + (name(title) ?? "حلقة") + "." + episode.pathExtension
        // Two episodes with one title.
        if FileManager.default.fileExists(atPath: documents.appending(path: path).path) { path = folder + "/" + episode.lastPathComponent }
        try? FileManager.default.createDirectory(at: documents.appending(path: folder), withIntermediateDirectories: true)
        return (try? FileManager.default.moveItem(at: episode, to: documents.appending(path: path))) == nil ? nil : path
    }
}
