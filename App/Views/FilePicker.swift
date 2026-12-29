import SwiftUI
import UniformTypeIdentifiers

/// The Files app, for choosing audio files or a whole folder.
///
/// Files come as copies made by iOS. `fileImporter` asks for the originals instead, which iOS refuses without
/// a word when the tool that installed the app signed it under another identifier: the Open button then does nothing.
struct FilePicker: UIViewControllerRepresentable {
    let isFolder: Bool
    let onPick: ([URL]) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // iOS cannot copy a folder, so that one is opened in place.
        let types: [UTType] = isFolder ? [.folder] : [.audio, .mpeg4Movie, .quickTimeMovie]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: !isFolder)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        #if DEBUG
        if let start = Demo.value("-from") { picker.directoryURL = URL(filePath: start) }
        #endif
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) { context.coordinator.onPick = onPick }
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var onPick: ([URL]) -> Void
        init(onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { onPick(urls) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { onPick([]) }
    }
}

/// Whether the app was signed under its own identifier. If not, iOS gives it no folders, only copies of files.
enum Signature {
    static let isOwn: Bool = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url), let id = identifier(in: data) else { return true }
        return id == Bundle.main.bundleIdentifier
    }()

    /// The identifier in a provisioning profile, without the team in front of it.
    static func identifier(in profile: Data) -> String? {
        guard let start = profile.range(of: Data("<?xml".utf8)), let end = profile.range(of: Data("</plist>".utf8)), start.lowerBound < end.lowerBound,
              let plist = try? PropertyListSerialization.propertyList(from: profile[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let id = (plist["Entitlements"] as? [String: Any])?["application-identifier"] as? String,
              let dot = id.firstIndex(of: ".") else { return nil }
        return String(id[id.index(after: dot)...])
    }
}
