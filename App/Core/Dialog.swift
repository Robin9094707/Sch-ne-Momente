import Foundation

/// Ein Platzhalter in einer Beschreibung: jemand wird genannt, aber die App weiß noch nicht, wer das ist.
struct Slot: Equatable, Hashable, Identifiable {
    /// Unter diesem Schlüssel wird die Antwort dauerhaft gemerkt, etwa „mama“ oder „name:mia“.
    let key: String
    let title: String
    /// „Meine Familie“ sind mehrere Menschen, „meine Mama“ ist genau einer.
    var isGroup = false
    var isExcluded = false
    /// Mehrere Menschen heißen so. Dann stehen nur diese zur Wahl.
    var among: [String] = []
    var id: String { key }

    var question: String {
        if !among.isEmpty { return "Welche Person meinst du mit \(title)?" }
        if key.hasPrefix("name:") { return "Wer ist \(title)?" }
        return isGroup ? "Wer gehört zu „\(title)“?" : "Wer ist \(Relation.article(key)) \(title)?"
    }
}

/// Familie und Freunde, wie man sie nennt.
enum Relation {
    /// `always`: „Mama“ meint immer die eigene. „Bruder“ erst mit „mein“ davor.
    private struct Entry { let key: String; let title: String; let forms: [String]; var always = false; var isGroup = false; var isFemale = true }
    private static let all: [Entry] = [
        .init(key: "mama", title: "Mama", forms: ["mama", "mami", "mutti", "mutter"], always: true),
        .init(key: "papa", title: "Papa", forms: ["papa", "papi", "vati", "vater"], always: true, isFemale: false),
        .init(key: "oma", title: "Oma", forms: ["oma", "omi", "grossmutter"], always: true),
        .init(key: "opa", title: "Opa", forms: ["opa", "opi", "grossvater"], always: true, isFemale: false),
        .init(key: "schwester", title: "Schwester", forms: ["schwester", "schwesterherz"]),
        .init(key: "bruder", title: "Bruder", forms: ["bruder"], isFemale: false),
        .init(key: "freundin", title: "Freundin", forms: ["freundin"]),
        .init(key: "freund", title: "Freund", forms: ["freund"], isFemale: false),
        .init(key: "frau", title: "Frau", forms: ["frau", "ehefrau"]),
        .init(key: "mann", title: "Mann", forms: ["mann", "ehemann"], isFemale: false),
        .init(key: "partnerin", title: "Partnerin", forms: ["partnerin", "verlobte"]),
        .init(key: "partner", title: "Partner", forms: ["partner", "verlobter", "verlobten", "schatz"], isFemale: false),
        .init(key: "tochter", title: "Tochter", forms: ["tochter"]),
        .init(key: "sohn", title: "Sohn", forms: ["sohn", "sohnes"], isFemale: false),
        .init(key: "tante", title: "Tante", forms: ["tante"]),
        .init(key: "onkel", title: "Onkel", forms: ["onkel"], isFemale: false),
        .init(key: "cousine", title: "Cousine", forms: ["cousine"]),
        .init(key: "cousin", title: "Cousin", forms: ["cousin"], isFemale: false),
        .init(key: "nichte", title: "Nichte", forms: ["nichte"]),
        .init(key: "neffe", title: "Neffe", forms: ["neffe", "neffen"], isFemale: false),
        .init(key: "chefin", title: "Chefin", forms: ["chefin"]),
        .init(key: "chef", title: "Chef", forms: ["chef"], isFemale: false),
        .init(key: "familie", title: "Meine Familie", forms: ["familie"], isGroup: true),
        .init(key: "eltern", title: "Meine Eltern", forms: ["eltern"], isGroup: true),
        .init(key: "grosseltern", title: "Meine Großeltern", forms: ["grosseltern"], isGroup: true),
        .init(key: "geschwister", title: "Meine Geschwister", forms: ["geschwister", "geschwistern"], isGroup: true),
        .init(key: "kinder", title: "Meine Kinder", forms: ["kinder", "kindern", "kids"], isGroup: true),
        .init(key: "enkel", title: "Meine Enkel", forms: ["enkel", "enkeln", "enkelkinder", "enkelkindern"], isGroup: true),
        .init(key: "freunde", title: "Meine Freunde", forms: ["freunde", "freunden", "freundinnen", "clique"], isGroup: true),
    ]
    private static let mine = ["mein", "meine", "meiner", "meinem", "meinen", "meines", "unser", "unsere", "unserer", "unserem", "unseren", "unseres"]

    static func article(_ key: String) -> String { all.first { $0.key == key }?.isFemale == false ? "dein" : "deine" }

    /// Zum Anbieten in der Personenansicht.
    static var choices: [(key: String, title: String)] { all.filter { !$0.isGroup }.map { ($0.key, $0.title) } }
    static func title(_ key: String) -> String? { key.hasPrefix("name:") ? nil : all.first { $0.key == key }?.title }

    /// Findet alle Verwandtschaftswörter und nimmt sie aus dem Text.
    static func take(from rest: inout String) -> [Slot] {
        var out: [Slot] = []
        func take(_ phrase: String) -> Bool {
            guard let r = rest.range(of: " \(phrase) ") else { return false }
            // „eine Mutter mit Kind“ beschreibt das Bild, nicht die eigene Mutter.
            if ["eine", "einer", "ein", "einem", "einen", "keine", "jede"].contains(where: { rest[..<r.lowerBound].hasSuffix(" " + $0) }) { return false }
            rest.replaceSubrange(r, with: " "); return true
        }
        for e in all {
            for form in e.forms.flatMap({ [$0, $0 + "s"] }) {
                let phrases = mine.map { $0 + " " + form } + (e.always ? [form] : [])
                if phrases.contains(where: { take("ohne " + $0) }) { out.append(Slot(key: e.key, title: e.title, isGroup: e.isGroup, isExcluded: true)); break }
                if phrases.contains(where: take) { out.append(Slot(key: e.key, title: e.title, isGroup: e.isGroup)); break }
            }
        }
        return out
    }
}

/// Eine Rückfrage mit Antworten zum Antippen, die nur anbietet, was es in dieser Mediathek wirklich gibt.
struct FollowUp: Equatable, Identifiable {
    struct Answer: Equatable, Hashable { let title: String; /** Wird an die Beschreibung angehängt. */ let text: String }
    let id: String
    let question: String
    let symbol: String
    let answers: [Answer]

    struct Library { var people: [String] = []; var years: [Int] = []; var places: [String] = []; var topics: [Topic] = [] }

    /// - Parameter count: So viele Bilder passen bisher. Bei sehr vielen lohnt sich das Nachfragen.
    static func next(for f: SearchFilter, count: Int, in library: Library, month: Int = Calendar.current.component(.month, from: .now)) -> [FollowUp] {
        guard f.isEmpty || count > 80 else { return [] }
        var out: [FollowUp] = []
        if f.people.isEmpty, f.anyOf.isEmpty, f.slots.isEmpty, !f.needsMe, f.wantsFaces != false, !library.people.isEmpty {
            out.append(.init(id: "wer", question: "Wer soll dabei sein?", symbol: "person.2.fill", answers: library.people.prefix(8).map { .init(title: $0, text: "mit \($0)") } + [.init(title: "Ganz egal, aber Menschen", text: "mit Menschen"), .init(title: "Nur Landschaft", text: "Landschaft")]))
        }
        if f.years.isEmpty, f.months.isEmpty, f.days.isEmpty, f.span == nil {
            let seasons = [("Sommer", 6...8), ("Herbst", 9...11), ("Winter", 12...14), ("Frühling", 3...5)].sorted { a, b in (a.1.contains(month) ? 0 : 1) < (b.1.contains(month) ? 0 : 1) }
            out.append(.init(id: "wann", question: "Aus welcher Zeit?", symbol: "calendar", answers: library.years.prefix(6).map { .init(title: String($0), text: String($0)) } + seasons.map { .init(title: "Im \($0.0)", text: "im \($0.0)") } + [.init(title: "Weihnachten", text: "Weihnachten")]))
        }
        if f.scene.isEmpty, f.labels.isEmpty, !library.topics.isEmpty {
            let words: [Topic: String] = [.beach: "am Strand", .mountains: "in den Bergen", .snow: "im Schnee", .sunset: "beim Sonnenuntergang", .party: "bei einer Party", .food: "beim Essen", .animals: "mit Tieren", .city: "in der Stadt", .flowers: "mit Blumen", .christmas: "am Weihnachtsbaum", .concert: "auf einem Konzert", .water: "am See"]
            out.append(.init(id: "was", question: "Was soll zu sehen sein?", symbol: "photo.fill", answers: library.topics.prefix(9).compactMap { t in words[t].map { .init(title: t.title, text: $0) } }))
        }
        if f.places.isEmpty, !library.places.isEmpty {
            out.append(.init(id: "wo", question: "Wo war das?", symbol: "mappin.and.ellipse", answers: library.places.prefix(8).map { .init(title: $0, text: "in \($0)") }))
        }
        if f.program == nil {
            out.append(.init(id: "wie", question: "Wie soll sich die Show anfühlen?", symbol: "theatermasks.fill", answers: [.init(title: "Ruhig", text: "ganz ruhig"), .init(title: "Romantisch", text: "romantisch"), .init(title: "Wild und schnell", text: "wild"), .init(title: "Wie im Kino", text: "wie im Kino"), .init(title: "Zum Raten", text: "als Quiz")]))
        }
        return Array(out.prefix(3))
    }

    static func add(_ answer: Answer, to text: String) -> String {
        let t = text.trimmingCharacters(in: CharacterSet(charactersIn: " ,.")); return t.isEmpty ? answer.text.prefix(1).uppercased() + answer.text.dropFirst() : t + ", " + answer.text
    }
}
