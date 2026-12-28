import CryptoKit
import Foundation

enum Folders {
    /// Shown in the Files app under "MY Pod". The user can drop audio straight into it.
    static let documents = URL.documentsDirectory
    static let support = make("MyPod")
    static let downloads = make("MyPod/Downloads", backedUp: false)
    static let artwork = make("MyPod/Artwork")

    private static func make(_ path: String, backedUp: Bool = true) -> URL {
        var url = URL.applicationSupportDirectory.appending(path: path, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        if !backedUp {
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        }
        return url
    }

    static func size(of folder: URL) -> Int64 {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        var total: Int64 = 0
        while let url = files?.nextObject() as? URL {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        }
        return total
    }
}

struct JSONFile<Value: Codable> {
    let url: URL

    func load() -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let value = try? JSONDecoder().decode(Value.self, from: data) { return value }
        // Set the unreadable file aside instead of writing over it: it may hold months of progress.
        let spare = url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date.now.timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: url, to: spare)
        return nil
    }

    func save(_ value: Value) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

extension String {
    /// A short, stable name for a file or an id.
    var fingerprint: String {
        SHA256.hash(data: Data(utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
    }
}
