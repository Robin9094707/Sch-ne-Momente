import Foundation

/// Alles, was die KI über eine Folie erfährt, und die Prüfung ihrer Antwort. Reine Logik, deshalb gut testbar.
enum CaptionPrompt {
    struct Facts {
        var place: String?
        var date: String?
        var daytime: String?
        var names: [String] = []
        var faces = 0
        var tags: [String] = []
        var photos = 1
    }

    static func rules(voice: CaptionVoice, tone: CaptionTone) -> String {
        var r = """
            Du schreibst Bildtexte für das private Fotoalbum der Menschen, die gerade zuschauen. \(tone.instruction) \
            Schreibe auf Deutsch.
            Oberste Regel: Erwähne nur, was auf genau diesen Bildern eindeutig sichtbar ist oder unten als Ort und Zeit angegeben wird. Erfinde keine Gegenstände, Speisen, Tiere, Tätigkeiten, Anlässe oder Wetter. Bist du unsicher, schreib nur über Ort, Zeit und Licht.
            Zähle oder beschreibe Menschen niemals von außen. Verboten sind Wendungen wie „zwei Personen“, „ein Mann und eine Frau“, „Menschen“, „das Foto zeigt“, „im Bild“ oder „zu sehen“.
            Erfinde keine Namen, Orte oder Beziehungen.
            """
        switch voice {
        case .names: r += "\nSind Namen angegeben, nenne die Menschen beim Namen. Sind keine angegeben, sprich sie mit „ihr“ und „euch“ an."
        case .you: r += "\nSprich die Menschen auf den Bildern immer mit „ihr“ und „euch“ an."
        case .neutral: r += "\nLass Menschen unerwähnt und beschreibe Stimmung, Ort und Dinge."
        }
        return r
    }

    static func text(_ f: Facts, voice: CaptionVoice) -> String {
        var lines: [String] = []
        if let p = f.place { lines.append("Ort: \(p)") }
        if let d = f.date { lines.append("Zeit: " + [d, f.daytime].compactMap { $0 }.joined(separator: ", ")) }
        if voice == .names, !f.names.isEmpty { lines.append("Namen der Menschen auf den Bildern: " + f.names.joined(separator: ", ")) }
        if f.faces == 0, f.names.isEmpty { lines.append("Es sind keine Gesichter erkennbar, sprich also über Ort und Stimmung.") }
        if !f.tags.isEmpty { lines.append("Automatisch erkannt (englisch): " + f.tags.prefix(6).joined(separator: ", ")) }
        return lines.joined(separator: "\n")
    }

    private static let banned = [
        #"\b(person|personen|menschen|leute|individu\w*|gruppe von)\b"#,
        #"\b(ein|der|einem|einen) (mann|junge)\b"#, #"\b(eine|die|einer) (frau)\b"#, #"\bein (paar|mädchen)\b"#,
        #"\b(foto|fotos|bild|bilder|aufnahme|collage)\b"#, #"\bzu sehen\b"#, #"\b(zeigt|zeigen)\b"#,
    ]

    /// Lehnt alles ab, was nach Bildbeschreibung statt nach Erinnerung klingt.
    static func isLovely(_ c: Caption) -> Bool {
        let all = (c.title + " " + c.text).lowercased()
        return !banned.contains { all.range(of: $0, options: .regularExpression) != nil }
    }

    /// Prüft den Text gegen das, was die Bilderkennung auf genau diesen Bildern gefunden hat.
    /// Nennt er ein bekanntes Motiv, das dort fehlt, ist es erfunden.
    static func isGrounded(_ c: Caption, tags: [String], place: String?) -> Bool {
        func tokens(_ s: String) -> [String] { SearchParser.plain(s).components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty } }
        let seen = Set(tags), given = Set(tokens(place ?? "")).union(["hause", "zuhause"])
        for word in tokens(c.title + " " + c.text) where !given.contains(word) {
            var needed = SearchParser.labels(for: word)
            // Auch in zusammengesetzten Wörtern suchen.
            if needed == nil { needed = SearchParser.words.filter { $0.key.count > 4 && (word.hasPrefix($0.key) || word.hasSuffix($0.key)) }.max { $0.key.count < $1.key.count }?.value }
            if let needed, seen.isDisjoint(with: needed) { return false }
        }
        return true
    }

    static func clean(_ title: String, _ text: String) -> Caption? {
        let junk = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"„“”*#"))
        var t = title.trimmingCharacters(in: junk)
        let s = text.trimmingCharacters(in: junk)
        if t.hasSuffix(".") { t.removeLast() }
        guard !t.isEmpty, t.count <= 60, s.count <= 200 else { return nil }
        return Caption(title: t, text: s)
    }

    /// Antwortformat für Gemma: „TITEL: …“, „SATZ: …“, „STIMMUNG: …“.
    static func parse(_ raw: String) -> (Caption, Mood?)? {
        var title = "", text = "", mood: Mood?
        for line in raw.components(separatedBy: .newlines) {
            let l = line.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "*#")))
            let u = l.uppercased()
            if u.hasPrefix("TITEL:") { title = String(l.dropFirst(6)) }
            if u.hasPrefix("SATZ:") { text = String(l.dropFirst(5)) }
            if u.hasPrefix("STIMMUNG:") { mood = Mood(word: String(l.dropFirst(9))) }
        }
        return clean(title, text).map { ($0, mood) }
    }
}
