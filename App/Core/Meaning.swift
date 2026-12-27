import Foundation

/// Zerlegt Text so, wie es das Sprachmodell gelernt hat (WordPiece, Groß- und Kleinschreibung zählt).
struct WordPieces: Sendable {
    static let length = 32
    private let ids: [String: Int32]
    private let unknown: Int32, start: Int32, end: Int32

    init(words: [String]) {
        ids = Dictionary(words.enumerated().map { ($1, Int32($0)) }, uniquingKeysWith: { a, _ in a })
        unknown = ids["[UNK]"] ?? 0; start = ids["[CLS]"] ?? 0; end = ids["[SEP]"] ?? 0
    }

    func encode(_ text: String) -> [Int32] {
        var words: [String] = [], word = ""
        func close() { if !word.isEmpty { words.append(word); word = "" } }
        for c in text.precomposedStringWithCanonicalMapping {
            if c.isWhitespace { close() } else if c.isPunctuation || c.isSymbol { close(); words.append(String(c)) } else { word.append(c) }
        }
        close()
        return [start] + words.flatMap(pieces).prefix(Self.length - 2) + [end]
    }

    private func pieces(_ word: String) -> [Int32] {
        var out: [Int32] = [], from = word.startIndex
        while from < word.endIndex {
            var to = word.endIndex, hit: Int32?
            while to > from {
                if let id = ids[(from == word.startIndex ? "" : "##") + word[from..<to]] { hit = id; break }
                to = word.index(before: to)
            }
            guard let hit else { return [unknown] }
            out.append(hit); from = to
        }
        return out
    }
}

/// Entscheidet, welche Bilder zu einer Beschreibung passen. `scores` ist die Ähnlichkeit über dem,
/// was ein Bild mit jedem beliebigen Satz gemeinsam hätte.
enum Meaning {
    static let sure: Float = 0.045
    static let maybe: Float = 0.028

    static func sort(_ scores: [String: Float]) -> (sure: Set<String>, maybe: [String]) {
        guard let top = scores.values.max(), top >= maybe else { return ([], []) }
        let line = max(sure, top * 0.52)
        let good = Set(scores.lazy.filter { $0.value >= line }.map(\.key))
        let open = scores.filter { $0.value >= maybe && $0.value < line && $0.value >= top * 0.35 }.sorted { ($0.value, $0.key) > ($1.value, $1.key) }.map(\.key)
        return (good, open)
    }
}

/// Eine gemerkte Beschreibung. Neue Fotos kommen von selbst dazu.
struct Wish: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var text: String
    var title: String
    /// Beispiele, die genau das Gemeinte zeigen, etwa den eigenen Roller.
    var liked: [String] = []
    var disliked: [String] = []
    var created = Date.now

    mutating func judge(_ asset: String, _ fits: Bool) {
        liked.removeAll { $0 == asset }; disliked.removeAll { $0 == asset }
        if fits { liked.append(asset) } else { disliked.append(asset) }
    }
}
