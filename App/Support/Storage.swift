import CryptoKit
import Foundation

enum Folders {
    /// Shown in the Files app under "MY Pod". The user can drop audio straight into it.
    static let documents = URL.documentsDirectory
    static let support = make("MyPod")
    static let artwork = make("MyPod/Artwork")

    private static func make(_ path: String) -> URL {
        let url = URL.applicationSupportDirectory.appending(path: path, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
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
    /// This text as the name of a file or folder, or nothing when no name is left.
    var fileName: String? {
        let clean = String(map { "/:.".contains($0) ? "-" : $0 }.prefix(60)).trimmingCharacters(in: .whitespacesAndNewlines)
        // iOS keeps a folder with this name for itself.
        return clean.isEmpty ? nil : clean == "Inbox" ? "Inbox-" : clean
    }

    /// A short, stable name for a file or an id.
    var fingerprint: String {
        SHA256.hash(data: Data(utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
    }
}
