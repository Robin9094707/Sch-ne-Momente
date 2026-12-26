import Foundation

/// Lädt große Dateien über den Hintergrunddienst von iOS. Der Download läuft weiter, wenn die App
/// geschlossen ist, und lässt sich nach einer Unterbrechung fortsetzen.
final class ModelDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let shared = ModelDownload()
    enum Event { case progress(Double), finished(URL), failed(String, canResume: Bool) }

    @MainActor var onEvent: ((Event) -> Void)? {
        didSet { let old = held; held = []; old.forEach { onEvent?($0) } }
    }
    var systemHandler: (() -> Void)?
    @MainActor private var held: [Event] = []
    private var lastStep = -1
    private var pausing = false
    /// Fertig geladen, aber noch nicht geprüft.
    static let kept = URL.applicationSupportDirectory.appending(path: "gemma.download")
    private static let identifier = "de.schoenemomente.gemma"
    private let resumeFile = URL.applicationSupportDirectory.appending(path: "gemma.fortsetzen")
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        c.sessionSendsLaunchEvents = true
        c.isDiscretionary = false
        c.timeoutIntervalForResource = 7 * 24 * 3600
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    var hasResumeData: Bool { FileManager.default.fileExists(atPath: resumeFile.path(percentEncoded: false)) }

    /// Verbindet sich nach einem Neustart wieder mit einem laufenden Download.
    func reconnect() {
        session.getAllTasks { [self] tasks in
            if let t = tasks.first(where: { $0.state == .running }) { send(.progress(Self.fraction(t.countOfBytesReceived, t.countOfBytesExpectedToReceive))) }
        }
    }

    func start(_ url: URL) {
        lastStep = -1; pausing = false
        session.getAllTasks { [self] tasks in
            guard !tasks.contains(where: { $0.state == .running }) else { return }
            if let data = try? Data(contentsOf: resumeFile) {
                try? FileManager.default.removeItem(at: resumeFile)
                session.downloadTask(withResumeData: data).resume()
            } else { session.downloadTask(with: url).resume() }
        }
    }

    func pause() {
        pausing = true
        session.getAllTasks { [self] tasks in
            for case let t as URLSessionDownloadTask in tasks { t.cancel { [self] data in keep(data); send(.failed("Angehalten", canResume: hasResumeData)) } }
        }
    }

    func discard() {
        pausing = true
        session.getAllTasks { $0.forEach { $0.cancel() } }
        try? FileManager.default.removeItem(at: resumeFile)
    }

    private func keep(_ data: Data?) {
        guard let data else { return }
        try? FileManager.default.createDirectory(at: resumeFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: resumeFile, options: .atomic)
    }

    private static func fraction(_ a: Int64, _ b: Int64) -> Double { min(1, Double(a) / Double(b > 0 ? b : GemmaStore.size)) }

    private func send(_ e: Event) { Task { @MainActor in if let onEvent { onEvent(e) } else { held.append(e) } } }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten w: Int64, totalBytesExpectedToWrite e: Int64) {
        let p = Self.fraction(w, e), step = Int(p * 500)
        if step != lastStep { lastStep = step; send(.progress(p)) }
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let code = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 || code == 206 else { send(.failed("Der Server hat mit \(code) geantwortet.", canResume: false)); return }
        let kept = Self.kept
        do {
            try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: kept)
            try FileManager.default.moveItem(at: location, to: kept)
            send(.finished(kept))
        } catch { send(.failed(error.localizedDescription, canResume: false)) }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, !pausing else { return }
        keep((error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data)
        send(.failed(error.localizedDescription, canResume: hasResumeData))
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async { [self] in systemHandler?(); systemHandler = nil }
    }
}
