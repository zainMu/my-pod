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
        context.coordinator.waitForFiles(from: picker)
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) { context.coordinator.onPick = onPick }
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        /// The picker closes first and hands over the files when they are ready. SwiftUI lets go of both this and the
        /// picker on closing, and the picker does not hold its delegate, so late files would reach nobody.
        private static var waiting: Coordinator?
        private var picker: UIDocumentPickerViewController?

        var onPick: ([URL]) -> Void
        init(onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }

        func waitForFiles(from picker: UIDocumentPickerViewController) {
            self.picker = picker
            Self.waiting = self
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { finish(urls) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish([]) }

        private func finish(_ urls: [URL]) {
            onPick(urls)
            picker = nil
            if Self.waiting === self { Self.waiting = nil }
        }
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
