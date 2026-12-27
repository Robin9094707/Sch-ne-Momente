import Foundation

/// Was die App über ein Foto weiß. Bleibt dauerhaft gespeichert, damit jedes Bild nur einmal analysiert wird.
struct Insight: Codable, Equatable, Sendable {
    var id: String
    var score: Float = 0
    var isDocument = false
    var tone = Tone()
    /// Gesichter bzw. Hauptmotiv, Ursprung oben links.
    var focus: CGRect?
    var faces = 0
    var tags: [String] = []
    /// Jedes einzelne Gesicht. `nil` heißt: noch mit einer älteren Fassung untersucht.
    var boxes: [CGRect]?
}

/// Ein schöner Ausschnitt aus einem Video.
struct VideoClip: Codable, Equatable, Sendable {
    var start: Double
    var length: Double
    var faces = 0
    /// Kennung, unter der das Standbild in der Gesichtsanalyse liegt.
    static func faceID(video: String, index: Int) -> String { "\(video)#\(index)" }
    static func split(_ id: String) -> (asset: String, clip: Int?) {
        guard let i = id.lastIndex(of: "#"), let n = Int(id[id.index(after: i)...]) else { return (id, nil) }
        return (String(id[..<i]), n)
    }

    /// Ausschnitt rund um einen Zeitpunkt, der sicher innerhalb des Videos liegt.
    static func around(_ time: Double, limit: Double, videoLength: Double) -> VideoClip? {
        let l = min(limit, videoLength)
        return trimmed(start: min(max(0, time - l / 2), videoLength - l), length: l, limit: limit, videoLength: videoLength)
    }

    /// Kürzt ein Highlight auf ein angenehmes Teilstück und lässt zu kurze weg.
    static func trimmed(start: Double, length: Double, limit: Double, videoLength: Double) -> VideoClip? {
        let s = max(0, start), l = min(length, limit, videoLength - s)
        return l >= 2 ? VideoClip(start: s, length: l) : nil
    }
}

struct VideoInsight: Codable, Equatable, Sendable { var id: String; var clips: [VideoClip] }

/// Anhängende Datei: eine Zeile je Eintrag. Selbst bei einem Absturz geht höchstens die letzte Zeile verloren.
struct LineLog<Entry: Codable & Sendable>: Sendable {
    let url: URL

    func load() -> [Entry] {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return [] }
        let decoder = JSONDecoder()
        return data.split(separator: 10).compactMap { try? decoder.decode(Entry.self, from: Data($0)) }
    }

    func append(_ entries: [Entry]) throws {
        guard !entries.isEmpty else { return }
        let encoder = JSONEncoder()
        var data = Data()
        for e in entries { data.append(try encoder.encode(e)); data.append(10) }
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            let end = try handle.seekToEnd()
            // Eine angebrochene letzte Zeile abschließen, damit sie den neuen Eintrag nicht mitreißt.
            if end > 0, let reader = try? FileHandle(forReadingFrom: url) {
                try? reader.seek(toOffset: end - 1)
                if (try? reader.read(upToCount: 1))?.first != 10 { data.insert(10, at: 0) }
                try? reader.close()
            }
            try handle.write(contentsOf: data)
        } else {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
    }

    func erase() { try? FileManager.default.removeItem(at: url) }
}

/// Restzeit aus dem bisherigen Tempo.
struct Pace {
    private var samples: [(time: Date, done: Int)] = []
    mutating func add(_ done: Int, at time: Date = .now) {
        samples.append((time, done))
        if samples.count > 20 { samples.removeFirst() }
    }
    func remaining(_ open: Int) -> String? {
        guard let a = samples.first, let b = samples.last, b.done > a.done, open > 0 else { return nil }
        let seconds = Double(open) * b.time.timeIntervalSince(a.time) / Double(b.done - a.done)
        if seconds < 60 { return "gleich fertig" }
        if seconds < 5400 { return "noch etwa \(Int((seconds / 60).rounded(.up))) Min." }
        return "noch etwa \(Int((seconds / 3600).rounded())) Std."
    }
}
