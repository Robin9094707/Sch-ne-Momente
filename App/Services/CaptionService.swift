import CryptoKit
import FoundationModels
import LiteRTLM
import UIKit

@Generable struct GeneratedCaption {
    @Guide(description: "Poetische Überschrift auf Deutsch, höchstens vier Wörter, ohne Anführungszeichen")
    var titel: String
    @Guide(description: "Ein warmer Satz auf Deutsch zu dem, was auf den Fotos zu sehen ist, höchstens 14 Wörter")
    var satz: String
}

@MainActor @Observable final class CaptionService {
    private(set) var lastError: String?
    let gemma = GemmaStore()
    private var busy = false
    private var task: Task<Caption?, Never>?

    private static let rules = """
        Du schreibst kurze Bildunterschriften für ein privates Fotoalbum. Schreibe auf Deutsch, warm und natürlich, nie kitschig. \
        Beschreibe nur, was wirklich zu sehen ist oder in den Angaben steht. Erfinde keine Namen, Orte oder Anlässe. \
        Nenne Personen nur, wenn eindeutig ist, wer zu sehen ist.
        """

    static var appleStatus: String {
        switch SystemLanguageModel.default.availability {
        case .available: SystemLanguageModel.default.supportsLocale(Locale(identifier: "de_DE")) ? "Bereit" : "Unterstützt gerade kein Deutsch"
        case .unavailable(.deviceNotEligible): "Dieses Gerät unterstützt Apple Intelligence nicht"
        case .unavailable(.appleIntelligenceNotEnabled): "Bitte Apple Intelligence in den iOS-Einstellungen einschalten"
        case .unavailable(.modelNotReady): "Das Modell wird von iOS noch geladen"
        case .unavailable: "Zurzeit nicht verfügbar"
        }
    }

    func cancel() { task?.cancel() }

    /// Liefert `nil`, wenn das Modell fehlt oder noch beschäftigt ist – die Show wartet nie auf die KI.
    func caption(images: [UIImage], facts: [String], provider: AIProvider) async -> Caption? {
        guard !busy, ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue else { return nil }
        busy = true
        defer { busy = false }
        let prompt = "Angaben: " + facts.joined(separator: "; ")
        let job = Task { () -> Caption? in
            do {
                let result: Caption? = switch provider {
                case .off: nil
                case .apple: try await Self.apple(images, prompt)
                case .gemma: try await gemma.caption(images.first, system: Self.rules, prompt: prompt)
                }
                lastError = nil
                return result
            } catch {
                if !(error is CancellationError) { lastError = error.localizedDescription }
                return nil
            }
        }
        task = job
        return await job.value
    }

    private static func apple(_ images: [UIImage], _ prompt: String) async throws -> Caption? {
        let model = SystemLanguageModel.default
        guard model.isAvailable, model.supportsLocale(Locale(identifier: "de_DE")) else { return nil }
        let session = LanguageModelSession(model: model, instructions: rules)
        var pictures: [CGImage] = []
        if model.capabilities.contains(.vision) {
            for image in images { if let cg = await image.byPreparingThumbnail(ofSize: fit(image.size, 768))?.cgImage { pictures.append(cg) } }
        }
        let answer = try await session.respond(generating: GeneratedCaption.self, options: GenerationOptions(temperature: 0.7, maximumResponseTokens: 160)) {
            prompt
            for picture in pictures { Attachment(picture) }
        }
        return clean(answer.content.titel, answer.content.satz)
    }

    nonisolated static func fit(_ s: CGSize, _ edge: CGFloat) -> CGSize {
        let k = min(1, edge / max(s.width, s.height, 1))
        return CGSize(width: s.width * k, height: s.height * k)
    }

    nonisolated static func clean(_ title: String, _ text: String) -> Caption? {
        let junk = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"„“”*#"))
        let t = title.trimmingCharacters(in: junk), s = text.trimmingCharacters(in: junk)
        guard !t.isEmpty, t.count <= 60, s.count <= 200 else { return nil }
        return Caption(title: t, text: s)
    }

    /// Erwartet „TITEL: …“ und „SATZ: …“.
    nonisolated static func parse(_ raw: String) -> Caption? {
        var title = "", text = ""
        for line in raw.components(separatedBy: .newlines) {
            let l = line.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "*#")))
            if l.uppercased().hasPrefix("TITEL:") { title = String(l.dropFirst(6)) }
            if l.uppercased().hasPrefix("SATZ:") { text = String(l.dropFirst(5)) }
        }
        return clean(title, text)
    }
}

/// Lädt und betreibt ein Gemma-Modell vollständig lokal (Google LiteRT-LM).
@MainActor @Observable final class GemmaStore {
    enum Status: Equatable { case missing, downloading(Double), checking, ready, failed(String) }

    static let size: Int64 = 2_481_831_936
    private static let sha = "3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415"
    private static let source = URL(string: "https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/c6a1202a829ddd234650c1adaebfa7215c935c8b/gemma-4-E2B-it.litertlm?download=true")!
    private static let folder = URL.applicationSupportDirectory.appending(path: "Gemma", directoryHint: .isDirectory)

    private(set) var status = Status.missing
    private(set) var modelName: String?
    private let runner = GemmaRunner()
    private var download: Task<Void, Never>?

    /// Gemma 4 E2B braucht rund 8 GB Arbeitsspeicher im Gerät.
    static var isSupported: Bool { ProcessInfo.processInfo.physicalMemory > 7_000_000_000 }

    init() { refresh() }

    private var file: URL? {
        (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil))?.first { $0.pathExtension == "litertlm" }
    }

    private func refresh() {
        modelName = file?.deletingPathExtension().lastPathComponent
        status = file == nil ? .missing : .ready
    }

    func startDownload() {
        guard download == nil else { return }
        status = .downloading(0)
        download = Task {
            defer { download = nil }
            do {
                let temp = try await Downloader.fetch(Self.source) { p in Task { @MainActor in if case .downloading = self.status { self.status = .downloading(p) } } }
                status = .checking
                guard try await Self.hash(temp) == Self.sha else {
                    try? FileManager.default.removeItem(at: temp)
                    status = .failed("Die geladene Datei ist beschädigt. Bitte erneut versuchen."); return
                }
                try await install(temp, name: "gemma-4-E2B-it")
            } catch is CancellationError { refresh()
            } catch let e as URLError where e.code == .cancelled { refresh()
            } catch { status = .failed(error.localizedDescription) }
        }
    }

    func cancelDownload() { download?.cancel() }

    func importModel(_ url: URL) async {
        status = .checking
        do {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let copy = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try await Task.detached { try FileManager.default.copyItem(at: url, to: copy) }.value
            try await install(copy, name: url.deletingPathExtension().lastPathComponent)
        } catch { status = .failed(error.localizedDescription) }
    }

    private func install(_ temp: URL, name: String) async throws {
        await runner.unload()
        try? FileManager.default.removeItem(at: Self.folder)
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        var target = Self.folder.appending(path: name + ".litertlm")
        try FileManager.default.moveItem(at: temp, to: target)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? target.setResourceValues(values)
        refresh()
    }

    func delete() async {
        await runner.unload()
        try? FileManager.default.removeItem(at: Self.folder)
        refresh()
    }

    func unload() async { await runner.unload() }

    func caption(_ image: UIImage?, system: String, prompt: String) async throws -> Caption? {
        guard Self.isSupported, status == .ready, let file, UIApplication.shared.applicationState == .active else { return nil }
        let small: UIImage? = if let image { await image.byPreparingThumbnail(ofSize: CaptionService.fit(image.size, 768)) } else { nil }
        let text = prompt + "\nAntworte in genau zwei Zeilen:\nTITEL: Überschrift mit höchstens vier Wörtern\nSATZ: ein Satz mit höchstens 14 Wörtern"
        let raw = try await runner.run(model: file.path(percentEncoded: false), system: system, prompt: text, jpeg: small?.jpegData(compressionQuality: 0.85))
        return CaptionService.parse(raw)
    }

    @concurrent private static func hash(_ url: URL) async throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var sha = SHA256()
        while let data = try autoreleasepool(invoking: { try handle.read(upToCount: 8 << 20) }), !data.isEmpty { sha.update(data: data) }
        return sha.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

actor GemmaRunner {
    private var engine: Engine?
    private var path: String?

    func unload() { engine = nil; path = nil }

    func run(model: String, system: String, prompt: String, jpeg: Data?) async throws -> String {
        if engine == nil || path != model {
            let cache = URL.cachesDirectory.path(percentEncoded: false)
            let fresh = Engine(engineConfig: try EngineConfig(modelPath: model, backend: .gpu, visionBackend: .gpu, maxNumTokens: 2048, cacheDir: cache))
            try await fresh.initialize()
            engine = fresh; path = model
        }
        guard let engine else { return "" }
        let chat = try await engine.createConversation(with: ConversationConfig(
            systemMessage: Message(system, role: .system),
            samplerConfig: try SamplerConfig(topK: 40, topP: 0.95, temperature: 0.7),
            thinkingConfig: ThinkingConfig(enableThinking: false)))
        defer { chat.close() }
        var parts: [Content] = []
        if let jpeg { parts.append(.imageData(jpeg)) }
        parts.append(.text(prompt))
        return try await chat.sendMessage(Message(contents: parts), maxOutputTokens: 120).toString
    }
}

private final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private var continuation: CheckedContinuation<URL, Error>?
    private let progress: @Sendable (Double) -> Void
    private var lastStep = -1

    private init(_ progress: @escaping @Sendable (Double) -> Void) { self.progress = progress }

    static func fetch(_ url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let delegate = Downloader(progress)
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.downloadTask(with: url)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in delegate.continuation = c; task.resume() }
        } onCancel: { task.cancel() }
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten w: Int64, totalBytesExpectedToWrite e: Int64) {
        let p = Double(w) / Double(e > 0 ? e : GemmaStore.size), step = Int(p * 200)
        if step != lastStep { lastStep = step; progress(p) }
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let code = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { finish(.failure(URLError(.badServerResponse))); return }
        let kept = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        finish(Result { try FileManager.default.moveItem(at: location, to: kept); return kept })
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) { if let error { finish(.failure(error)) } }

    private func finish(_ r: Result<URL, Error>) { continuation?.resume(with: r); continuation = nil }
}
