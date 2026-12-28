import Foundation
import Observation

/// Downloads episodes for listening offline. iOS carries on with them when the app is closed.
@MainActor @Observable
final class Downloader: NSObject {
    private(set) var progress: [String: Double] = [:]
    var problem: String?
    /// iOS hands this over when it wakes the app for finished downloads.
    @ObservationIgnored var whenDone: (() -> Void)?
    @ObservationIgnored private let library: Library
    @ObservationIgnored private var session: URLSession!

    init(library: Library) {
        self.library = library
        super.init()
        let setup = URLSessionConfiguration.background(withIdentifier: "com.zainmu.mypod.downloads")
        setup.sessionSendsLaunchEvents = true
        setup.isDiscretionary = false
        session = URLSession(configuration: setup, delegate: self, delegateQueue: nil)
        session.getAllTasks { [weak self] tasks in
            let ids = tasks.compactMap(\.taskDescription)
            Task { @MainActor in ids.forEach { self?.progress[$0] = self?.progress[$0] ?? 0 } }
        }
    }

    func start(_ item: MediaItem) {
        guard case .stream(let url) = item.source, item.download == nil, progress[item.id] == nil else { return }
        if library.items[item.id] == nil { library.put(item) }
        progress[item.id] = 0
        let task = session.downloadTask(with: url)
        task.taskDescription = item.id
        task.resume()
    }

    func cancel(_ id: String) {
        progress[id] = nil
        session.getAllTasks { tasks in tasks.filter { $0.taskDescription == id }.forEach { $0.cancel() } }
    }

    func remove(_ item: MediaItem) {
        guard let name = item.download else { return }
        try? FileManager.default.removeItem(at: Folders.downloads.appending(path: name))
        library.update(item.id) { $0.download = nil }
    }

    private func finish(_ id: String, file: String) {
        progress[id] = nil
        library.update(id) { $0.download = file }
        library.saveNow()
    }

    private func fail(_ id: String, _ message: String) {
        guard progress.removeValue(forKey: id) != nil else { return }
        problem = message
    }
}

extension Downloader: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = task.taskDescription, totalBytesExpectedToWrite > 0 else { return }
        let share = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor in
            // Often enough for a ring, seldom enough not to redraw the list all the time.
            guard let known = progress[id], share - known > 0.01 else { return }
            progress[id] = share
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let id = task.taskDescription else { return }
        let status = (task.response as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(status) else {
            Task { @MainActor in fail(id, "تعذّر تنزيل الحلقة (رمز \(status)).") }
            return
        }
        // The file is gone once this method returns, so it moves right away.
        let suggested = (task.response?.suggestedFilename as NSString?)?.pathExtension.lowercased() ?? ""
        let original = task.originalRequest?.url?.pathExtension.lowercased() ?? ""
        let kind = [suggested, original].first { FileLibrary.kinds.contains($0) } ?? "mp3"
        let name = id.fingerprint + "." + kind
        let target = Folders.downloads.appending(path: name)
        try? FileManager.default.removeItem(at: target)
        do {
            try FileManager.default.moveItem(at: location, to: target)
            Task { @MainActor in finish(id, file: name) }
        } catch {
            Task { @MainActor in fail(id, "تعذّر حفظ الحلقة. قد تكون مساحة الهاتف ممتلئة.") }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let id = task.taskDescription, let error, (error as? URLError)?.code != .cancelled else { return }
        Task { @MainActor in fail(id, Failure.text(for: error)) }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in
            whenDone?()
            whenDone = nil
        }
    }
}
