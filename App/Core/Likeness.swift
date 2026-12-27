import Foundation

/// Erkennt fast gleiche Bilder, damit von einer Serie nur das schönste gezeigt wird.
enum Likeness {
    struct Shot: Sendable { var id: String; var date: Date?; var score: Float }

    static func cosine(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot: Float = 0, x: Float = 0, y: Float = 0
        for i in a.indices { dot += a[i] * b[i]; x += a[i] * a[i]; y += b[i] * b[i] }
        return x > 0 && y > 0 ? dot / (x * y).squareRoot() : 0
    }

    /// Kurz hintereinander aufgenommen genügt große Ähnlichkeit, sonst muss es praktisch dasselbe Bild sein.
    static func isTwin(_ a: [Float], _ b: [Float], apart: TimeInterval) -> Bool {
        let s = cosine(a, b)
        return s > 0.985 || (s > 0.93 && abs(apart) < 600)
    }

    /// Alle Bilder, die nur eine schwächere Fassung eines anderen sind. Verglichen wird innerhalb von zehn Minuten.
    static func doubles(_ shots: [Shot], vector: (String) -> [Float]?) -> Set<String> {
        var out: Set<String> = [], near: [(shot: Shot, vector: [Float]?)] = []
        for s in shots.filter({ $0.date != nil }).sorted(by: { $0.date! < $1.date! }) {
            near.removeAll { s.date!.timeIntervalSince($0.shot.date!) > 600 }
            let v = vector(s.id)
            let hit = near.firstIndex { n in
                let gap = s.date!.timeIntervalSince(n.shot.date!)
                if gap < 2 { return true }
                guard let v, let w = n.vector else { return false }
                return isTwin(v, w, apart: gap)
            }
            guard let hit else { near = (near + [(s, v)]).suffix(12); continue }
            if s.score > near[hit].shot.score { out.insert(near[hit].shot.id); near[hit] = (s, v) } else { out.insert(s.id) }
        }
        return out
    }
}

/// Merkt sich, welche Bilder schon auf einer besonderen Folie waren, auch über den Abend hinaus.
struct Spent: Codable, Equatable {
    private(set) var at: [String: Date] = [:]
    static let rest = 45.0 * 86400

    func isFresh(_ id: String, now: Date = .now) -> Bool { at[id].map { now.timeIntervalSince($0) > Self.rest } ?? true }

    mutating func add(_ ids: [String], now: Date = .now) {
        at = at.filter { now.timeIntervalSince($0.value) <= Self.rest }
        for id in ids { at[id] = now }
    }

    static func load() -> Spent { UserDefaults.standard.data(forKey: "besondereBilder").flatMap { try? JSONDecoder().decode(Spent.self, from: $0) } ?? Spent() }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "besondereBilder") }
}

/// Verteilt eine Auswahl gleichmäßig über alle Jahre, aber jedes Mal ein wenig anders.
enum YearPicker {
    static func pick<R: RandomNumberGenerator>(_ years: [Int], count: Int, using random: inout R) -> [Int] {
        let years = years.sorted(), n = min(count, years.count)
        guard n > 0 else { return [] }
        return (0..<n).map { years[Int.random(in: ($0 * years.count / n)..<(($0 + 1) * years.count / n), using: &random)] }
    }
}
