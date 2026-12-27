import CryptoKit
import FoundationModels
import LiteRTLM
import UIKit

@Generable enum GeneratedMood { case ruhig, froehlich, romantisch, abenteuerlich, festlich, nostalgisch }

@Generable struct GeneratedCaption {
    @Guide(description: "Was auf genau diesen Bildern eindeutig zu erkennen ist, nur Sichtbares, in wenigen Stichworten")
    var detail: String
    @Guide(description: "Überschrift auf Deutsch, höchstens fünf Wörter, ohne Punkt, nur mit Dingen aus detail")
    var titel: String
    @Guide(description: "Ein Satz auf Deutsch, höchstens 14 Wörter, der sich wie eine Erinnerung anfühlt und nichts nennt, was nicht in detail steht")
    var satz: String
    @Guide(description: "Die Stimmung des Augenblicks")
    var stimmung: GeneratedMood
}

/// Schreibt Bildtexte und bestimmt die Stimmung – vollständig auf dem Gerät.
@MainActor @Observable final class CaptionService {
    struct Answer { var caption: Caption; var mood: Mood? }

    private(set) var lastError: String?
    private(set) var written = 0
    let gemma = GemmaStore()
    private var busy = false
    private var task: Task<Answer?, Never>?

    static var appleStatus: String {
        switch SystemLanguageModel.default.availability {
        case .available:
            SystemLanguageModel.default.supportsLocale(Locale(identifier: "de_DE"))
                ? (SystemLanguageModel.default.capabilities.contains(.vision) ? "Bereit, sieht deine Fotos" : "Bereit") : "Unterstützt gerade kein Deutsch"
        case .unavailable(.deviceNotEligible): "Dieses Gerät unterstützt Apple Intelligence nicht"
        case .unavailable(.appleIntelligenceNotEnabled): "Bitte Apple Intelligence in den iOS-Einstellungen einschalten"
        case .unavailable(.modelNotReady): "Das Modell wird von iOS noch geladen"
        case .unavailable: "Zurzeit nicht verfügbar"
        }
    }

    func cancel() { task?.cancel() }

    /// Liefert `nil`, wenn das Modell fehlt oder noch beschäftigt ist – die Show wartet nie auf die KI.
    func caption(images: [UIImage], facts: CaptionPrompt.Facts, settings: ShowSettings) async -> Answer? {
        guard !busy, ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue else { return nil }
        busy = true
        defer { busy = false }
        let rules = CaptionPrompt.rules(voice: settings.voice, tone: settings.captionTone)
        let prompt = CaptionPrompt.text(facts, voice: settings.voice)
        let job = Task { () -> Answer? in
            do {
                // Klingt der erste Versuch nach Bildbeschreibung oder ist etwas erfunden, gibt es genau einen zweiten.
                for attempt in 0..<2 {
                    try Task.checkCancellation()
                    let p = attempt == 0 ? prompt : prompt + "\nWichtig: Beschreibe niemanden von außen und erwähne keine Fotos. Nenne keine Gegenstände, Speisen oder Tiere, sondern nur Ort, Zeit und Stimmung."
                    let answer: Answer? = switch settings.ai {
                    case .off: nil
                    case .apple: try await Self.apple(images, rules: rules, prompt: p)
                    case .gemma: try await gemma.caption(Self.sheet(images), system: rules, prompt: p)
                    }
                    guard let answer else { return nil }
                    if CaptionPrompt.isLovely(answer.caption), CaptionPrompt.isGrounded(answer.caption, tags: facts.tags, place: facts.place) { lastError = nil; written += 1; return answer }
                }
                return nil
            } catch {
                if !(error is CancellationError) { lastError = error.localizedDescription }
                return nil
            }
        }
        task = job
        return await job.value
    }

    /// Gemma nimmt nur ein Bild an, deshalb kommen alle Fotos der Folie auf einen Bogen.
    private static func sheet(_ images: [UIImage]) -> UIImage? {
        guard images.count > 1 else { return images.first }
        let list = images.prefix(4), side: CGFloat = 512, rows = CGFloat((list.count + 1) / 2)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side * 2, height: side * rows), format: format).image { c in
            for (i, image) in list.enumerated() {
                let s = fit(image.size, side - 8), x = CGFloat(i % 2) * side, y = CGFloat(i / 2) * side
                image.draw(in: CGRect(x: x + (side - s.width) / 2, y: y + (side - s.height) / 2, width: s.width, height: s.height))
            }
        }
    }

    private static func apple(_ images: [UIImage], rules: String, prompt: String) async throws -> Answer? {
        let model = SystemLanguageModel.default
        guard model.isAvailable, model.supportsLocale(Locale(identifier: "de_DE")) else { return nil }
        let session = LanguageModelSession(model: model, instructions: rules)
        var pictures: [CGImage] = []
        if model.capabilities.contains(.vision) {
            for image in images.prefix(3) { if let cg = await image.byPreparingThumbnail(ofSize: fit(image.size, 768))?.cgImage { pictures.append(cg) } }
        }
        let answer = try await session.respond(generating: GeneratedCaption.self, options: GenerationOptions(temperature: 0.4, maximumResponseTokens: 240)) {
            prompt
            for picture in pictures { Attachment(picture) }
        }.content
        let mood: Mood = switch answer.stimmung {
        case .ruhig: .calm
        case .froehlich: .joyful
        case .romantisch: .romantic
        case .abenteuerlich: .adventure
        case .festlich: .festive
        case .nostalgisch: .nostalgic
        }
        return CaptionPrompt.clean(answer.titel, answer.satz).map { Answer(caption: $0, mood: mood) }
    }

    nonisolated static func fit(_ s: CGSize, _ edge: CGFloat) -> CGSize {
        let k = min(1, edge / max(s.width, s.height, 1))
        return CGSize(width: s.width * k, height: s.height * k)
    }
}

/// Verwaltet ein Gemma-Modell, das vollständig lokal läuft (Google LiteRT-LM).
@MainActor @Observable final class GemmaStore {
    enum Status: Equatable { case missing, downloading(Double), paused, checking, ready, failed(String) }

    nonisolated static let size: Int64 = 2_481_831_936
    private static let sha = "3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415"
    private static let source = URL(string: "https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/c6a1202a829ddd234650c1adaebfa7215c935c8b/gemma-4-E2B-it.litertlm?download=true")!
    private static let folder = URL.applicationSupportDirectory.appending(path: "Gemma", directoryHint: .isDirectory)

    private(set) var status = Status.missing
    private(set) var modelName: String?
    private let runner = GemmaRunner()

    /// Gemma 4 E2B braucht rund 8 GB Arbeitsspeicher im Gerät.
    static var isSupported: Bool { ProcessInfo.processInfo.physicalMemory > 7_000_000_000 }

    init() {
        refresh()
        ModelDownload.shared.onEvent = { [weak self] event in
            guard let self else { return }
            switch event {
            case .progress(let p):
                self.status = .downloading(p)
                BackgroundWork.shared.update(.gemma, fraction: p, subtitle: "\(Int(p * 100)) % geladen")
            case .finished(let url): Task { await self.verify(url) }
            case .failed(let message, let canResume):
                self.status = canResume ? .paused : .failed(message)
                BackgroundWork.shared.finish(.gemma, success: false)
            }
        }
    }

    /// Wurde die App während der Prüfung beendet, wird sie jetzt nachgeholt.
    func finishPending() { if FileManager.default.fileExists(atPath: ModelDownload.kept.path(percentEncoded: false)), status != .checking { Task { await verify(ModelDownload.kept) } } }

    private var file: URL? {
        (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil))?.first { $0.pathExtension == "litertlm" }
    }

    private func refresh() {
        modelName = file?.deletingPathExtension().lastPathComponent
        status = file != nil ? .ready : ModelDownload.shared.hasResumeData ? .paused : .missing
    }

    func startDownload() {
        status = .downloading(0)
        BackgroundWork.shared.request(.gemma, title: "Gemma wird geladen", subtitle: "2,5 GB")
        ModelDownload.shared.start(Self.source)
    }

    func pauseDownload() { ModelDownload.shared.pause() }
    func cancelDownload() { ModelDownload.shared.discard(); BackgroundWork.shared.finish(.gemma, success: false); refresh() }

    private func verify(_ temp: URL) async {
        status = .checking
        do {
            guard try await Self.hash(temp) == Self.sha else {
                try? FileManager.default.removeItem(at: temp)
                status = .failed("Die geladene Datei ist beschädigt. Bitte erneut versuchen.")
                BackgroundWork.shared.finish(.gemma, success: false)
                return
            }
            try await install(temp, name: "gemma-4-E2B-it")
            BackgroundWork.shared.finish(.gemma, success: true)
        } catch { status = .failed(error.localizedDescription); BackgroundWork.shared.finish(.gemma, success: false) }
    }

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

    func caption(_ image: UIImage?, system: String, prompt: String) async throws -> CaptionService.Answer? {
        guard Self.isSupported, status == .ready, let file, UIApplication.shared.applicationState == .active else { return nil }
        let small: UIImage? = if let image { await image.byPreparingThumbnail(ofSize: CaptionService.fit(image.size, 768)) } else { nil }
        let text = prompt + """
            \n\nAntworte in genau drei Zeilen:
            TITEL: Überschrift mit höchstens fünf Wörtern
            SATZ: ein Satz mit höchstens 14 Wörtern, nur über tatsächlich Sichtbares, Ort und Zeit
            STIMMUNG: ruhig, fröhlich, romantisch, abenteuerlich, festlich oder nostalgisch
            """
        let raw = try await runner.run(model: file.path(percentEncoded: false), system: system, prompt: text, jpeg: small?.jpegData(compressionQuality: 0.85))
        return CaptionPrompt.parse(raw).map { CaptionService.Answer(caption: $0.0, mood: $0.1) }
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
            samplerConfig: try SamplerConfig(topK: 40, topP: 0.9, temperature: 0.4),
            thinkingConfig: ThinkingConfig(enableThinking: false)))
        defer { chat.close() }
        var parts: [Content] = []
        if let jpeg { parts.append(.imageData(jpeg)) }
        parts.append(.text(prompt))
        return try await chat.sendMessage(Message(contents: parts), maxOutputTokens: 160).toString
    }
}
