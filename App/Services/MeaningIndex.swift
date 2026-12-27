import CoreML
import UIKit
import Vision

/// Bild-Text-Modell (CLIP), das Bilder und deutsche Beschreibungen vergleichbar macht. Läuft nur auf dem Gerät.
actor MeaningModel {
    static let shared = MeaningModel()
    nonisolated static var isAvailable: Bool { imageURL != nil && Bundle.main.url(forResource: "clip-woerter", withExtension: "txt") != nil }
    private nonisolated static var imageURL: URL? { Bundle.main.url(forResource: "ClipBild", withExtension: "mlmodelc") }
    private var image: MLModel?
    private var text: MLModel?
    private var pieces: WordPieces?
    private var neutral: [Float]?
    private var lastText = Date.distantPast

    private static var configuration: MLModelConfiguration {
        let c = MLModelConfiguration()
        #if targetEnvironment(simulator)
        c.computeUnits = .cpuOnly
        #else
        // Ohne GPU: Die gehört der laufenden Show und ist im Hintergrund ohnehin verboten.
        c.computeUnits = .cpuAndNeuralEngine
        #endif
        return c
    }

    func vector(_ picture: CGImage, orientation: CGImagePropertyOrientation) async -> [Float]? {
        guard let url = Self.imageURL else { return nil }
        if image == nil { image = try? await MLModel.load(contentsOf: url, configuration: Self.configuration) }
        guard let image, let input = try? MLFeatureValue(cgImage: picture, orientation: orientation, pixelsWide: 224, pixelsHigh: 224, pixelFormatType: kCVPixelFormatType_32BGRA, options: [.cropAndScale: VNImageCropAndScaleOption.scaleFill.rawValue]),
              let out = try? await image.prediction(from: MLDictionaryFeatureProvider(dictionary: ["image": input])) else { return nil }
        return Self.floats(out)
    }

    /// Richtung der Beschreibung abzüglich dessen, was jeder Satz mit jedem Bild gemeinsam hat.
    func query(_ description: String) async -> [Float]? {
        guard let a = await sentence(description) else { return nil }
        if neutral == nil {
            var sum = [Float](repeating: 0, count: 512), n: Float = 0
            for s in ["ein Foto", "ein Bild von etwas", "Menschen", "drinnen", "draußen", "ein Gegenstand"] { if let v = await sentence(s) { for i in 0..<512 { sum[i] += v[i] }; n += 1 } }
            guard n > 0 else { return nil }
            neutral = sum.map { $0 / n }
        }
        let b = neutral!
        // Das Sprachmodell ist groß und wird nur beim Suchen gebraucht.
        lastText = .now
        Task { try? await Task.sleep(for: .seconds(90)); if Date.now.timeIntervalSince(lastText) > 85 { text = nil } }
        return (0..<512).map { a[$0] - b[$0] }
    }

    private func sentence(_ s: String) async -> [Float]? {
        if pieces == nil, let url = Bundle.main.url(forResource: "clip-woerter", withExtension: "txt"), let raw = try? String(contentsOf: url, encoding: .utf8) { pieces = WordPieces(words: raw.components(separatedBy: "\n")) }
        if text == nil, let url = Bundle.main.url(forResource: "ClipText", withExtension: "mlmodelc") { text = try? await MLModel.load(contentsOf: url, configuration: Self.configuration) }
        let n = WordPieces.length
        guard let pieces, let text, let ids = try? MLMultiArray(shape: [1, NSNumber(value: n)], dataType: .int32), let mask = try? MLMultiArray(shape: [1, NSNumber(value: n)], dataType: .float32) else { return nil }
        let list = pieces.encode(s)
        for i in 0..<n { ids[i] = NSNumber(value: i < list.count ? list[i] : 0); mask[i] = i < list.count ? 1 : 0 }
        guard let out = try? await text.prediction(from: MLDictionaryFeatureProvider(dictionary: ["ids": ids, "mask": mask])) else { return nil }
        return Self.floats(out)
    }

    private static func floats(_ f: MLFeatureProvider) -> [Float]? {
        guard let a = f.featureValue(for: "vector")?.multiArrayValue, a.count == 512 else { return nil }
        return (0..<512).map { a[$0].floatValue }
    }
}

/// Speichert zu jedem Bild 512 Zahlen, die seinen Inhalt beschreiben – gut ein halbes Kilobyte je Foto.
final class VectorStore: @unchecked Sendable {
    static let shared = VectorStore(url: .applicationSupportDirectory.appending(path: "Index/bedeutung.bin"))
    private static let head = 96, size = 96 + 512
    private let url: URL
    private let lock = NSLock()
    private var data = Data()
    private var rows: [String: Int] = [:]
    private var isOpen = false

    init(url: URL) { self.url = url }

    private func open() {
        guard !isOpen else { return }
        isOpen = true
        data = (try? Data(contentsOf: url)) ?? Data()
        // Ein beim Beenden angebrochener letzter Eintrag fällt weg.
        let whole = data.count / Self.size * Self.size
        if whole != data.count { data = data.prefix(whole); try? data.write(to: url, options: .atomic) }
        data.withUnsafeBytes { p in
            for r in 0..<(whole / Self.size) { let at = r * Self.size, n = Int(p[at]); rows[String(decoding: p[(at + 1)..<(at + 1 + min(n, 90))], as: UTF8.self)] = r }
        }
    }

    var ids: Set<String> { lock.withLock { open(); return Set(rows.keys) } }

    func append(_ entries: [(id: String, vector: [Float])]) {
        guard !entries.isEmpty else { return }
        lock.withLock {
            open()
            var fresh = Data()
            for e in entries where e.vector.count == 512 && e.id.utf8.count <= 90 {
                let top = max(e.vector.reduce(0) { max($0, abs($1)) }, 1e-6), step = top / 127
                var row = [UInt8](repeating: 0, count: Self.size)
                row[0] = UInt8(e.id.utf8.count)
                for (i, b) in e.id.utf8.enumerated() { row[1 + i] = b }
                withUnsafeBytes(of: step.bitPattern.littleEndian) { for i in 0..<4 { row[92 + i] = $0[i] } }
                for i in 0..<512 { row[Self.head + i] = UInt8(bitPattern: Int8(max(-127, min(127, (e.vector[i] / step).rounded())))) }
                rows[e.id] = (data.count + fresh.count) / Self.size
                fresh.append(contentsOf: row)
            }
            data.append(fresh)
            if let h = try? FileHandle(forWritingTo: url) { defer { try? h.close() }; _ = try? h.seekToEnd(); try? h.write(contentsOf: fresh) }
            else { try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); try? data.write(to: url) }
        }
    }

    func erase() { lock.withLock { data = Data(); rows = [:]; isOpen = true; try? FileManager.default.removeItem(at: url) } }

    func vector(_ id: String) -> [Float]? {
        lock.withLock {
            open()
            return rows[id].map { r in data.withUnsafeBytes { p in let s = Self.step(p, r); return (0..<512).map { Float(Int8(bitPattern: p[r * Self.size + Self.head + $0])) * s } } }
        }
    }

    private static func step(_ p: UnsafeRawBufferPointer, _ r: Int) -> Float { Float(bitPattern: UInt32(littleEndian: p.loadUnaligned(fromByteOffset: r * size + 92, as: UInt32.self))) }

    /// Ähnlichkeit aller Bilder zu einer Richtung. Videos zählen mit ihrer besten Stelle.
    func scores(_ q: [Float]) -> [String: Float] {
        let (all, bytes) = lock.withLock { open(); return (rows, data) }
        var out: [String: Float] = [:]; out.reserveCapacity(all.count)
        bytes.withUnsafeBytes { p in
            guard let base = p.baseAddress else { return }
            q.withUnsafeBufferPointer { q in
                for (id, r) in all {
                    let v = base.advanced(by: r * Self.size + Self.head).assumingMemoryBound(to: Int8.self)
                    var sum: Float = 0
                    for i in 0..<512 { sum += Float(v[i]) * q[i] }
                    let asset = VideoClip.split(id).asset, s = sum * Self.step(p, r)
                    out[asset] = max(out[asset] ?? -9, s)
                }
            }
        }
        return out
    }
}
