import Foundation

/// Versteht Suchen wie „Strand Sommer 2021“, „Weihnachten mit Mia“ oder „letztes Jahr in Barcelona“.
struct SearchFilter: Equatable {
    struct Term: Equatable, Hashable { var title: String; var symbol: String }
    /// Jede Gruppe muss mit mindestens einem Bezeichner passen.
    var labels: [Set<String>] = []
    var years: Set<Int> = []
    var months: Set<Int> = []
    /// Kalendertage als Monat × 100 + Tag. Gelten zusätzlich zu `labels` der Festtage.
    var days: Set<Int> = []
    var hours: Set<Int> = []
    var weekdays: Set<Int> = []
    var places: Set<String> = []
    var people: [String] = []
    var without: [String] = []
    var onlyVideos = false, onlyLive = false, onlyFavorites = false, wantsFaces: Bool?
    var terms: [Term] = []
    var unknown: [String] = []
    /// Was auf dem Bild zu sehen sein soll, in den Worten des Menschen.
    var scene = ""
    /// „mit mir“, aber die App weiß noch nicht, wer das ist.
    var needsMe = false

    var isEmpty: Bool { terms.isEmpty }

    struct Facts { var date: Date?; var cell: String?; var isFavorite = false; var isVideo = false; var isLive = false; var tags: [String] = []; var faces: Int? }

    /// Personen werden getrennt geprüft, weil sie aus Apple Fotos stammen können.
    func matches(_ f: Facts, calendar: Calendar = .current) -> Bool {
        if onlyVideos, !f.isVideo { return false }
        if onlyLive, !f.isLive { return false }
        if onlyFavorites, !f.isFavorite { return false }
        if let w = wantsFaces, let n = f.faces { if w != (n > 0) { return false } } else if wantsFaces == true { return false }
        if !places.isEmpty { guard let c = f.cell, places.contains(c) else { return false } }
        if !years.isEmpty || !months.isEmpty || !days.isEmpty || !hours.isEmpty || !weekdays.isEmpty {
            guard let d = f.date else { return false }
            let c = calendar.dateComponents([.year, .month, .day, .hour, .weekday], from: d)
            if !years.isEmpty, !years.contains(c.year!) { return false }
            if !months.isEmpty, !months.contains(c.month!) { return false }
            if !days.isEmpty, !days.contains(c.month! * 100 + c.day!) { return false }
            if !hours.isEmpty, !hours.contains(c.hour!) { return false }
            if !weekdays.isEmpty, !weekdays.contains(c.weekday!) { return false }
        }
        return labels.allSatisfy { !$0.isDisjoint(with: f.tags) }
    }
}

enum SearchParser {
    static let words: [String: [String]] = [
        "strand": ["beach", "shore", "sand"], "meer": ["ocean", "beach", "shore"], "wasser": ["water", "water_body", "ocean", "lake", "river"], "see": ["lake"], "fluss": ["river"],
        "wasserfall": ["waterfall"], "boot": ["boat"], "schiff": ["boat", "ship"], "pool": ["pool"], "schwimmen": ["swimming", "pool"],
        "berg": ["mountain", "hill"], "berge": ["mountain", "hill"], "wandern": ["hiking", "mountain", "trail"], "wald": ["forest", "tree"], "baum": ["tree"], "natur": ["land", "forest", "plant"],
        "schnee": ["snow"], "ski": ["skiing"], "skifahren": ["skiing"], "eis": ["ice_cream", "ice"], "himmel": ["sky"], "wolken": ["cloudy"], "sonnenuntergang": ["sunset_sunrise"], "sonnenaufgang": ["sunset_sunrise"], "abendhimmel": ["sunset_sunrise"],
        "regenbogen": ["rainbow"], "nachthimmel": ["night_sky"], "sterne": ["night_sky"], "mond": ["moon"], "feuerwerk": ["fireworks"], "feuer": ["fire", "bonfire"], "kerze": ["candle"],
        "blume": ["flower", "blossom"], "blumen": ["flower", "blossom"], "garten": ["garden"], "park": ["park"], "rose": ["rose"],
        "hund": ["dog"], "katze": ["cat"], "pferd": ["horse"], "vogel": ["bird"], "tier": ["animal"], "tiere": ["animal"], "zoo": ["zoo", "animal"], "fisch": ["fish"], "kuh": ["cow"], "schaf": ["sheep"], "schmetterling": ["butterfly"],
        "kuchen": ["cake", "birthday_cake", "dessert"], "torte": ["cake", "birthday_cake"], "essen": ["food"], "pizza": ["pizza"], "kaffee": ["coffee"], "nachtisch": ["dessert"], "wein": ["wine"], "bier": ["beer"], "getrank": ["drink"], "obst": ["fruit"], "grillen": ["barbecue", "grill"], "restaurant": ["restaurant"], "sushi": ["sushi"], "burger": ["hamburger"],
        "party": ["celebration", "balloon"], "feier": ["celebration", "balloon", "cake"], "hochzeit": ["wedding", "wedding_dress"], "braut": ["wedding_dress", "bride"], "geburtstag": ["birthday_cake", "balloon", "cake"], "luftballon": ["balloon"],
        "weihnachtsbaum": ["christmas_tree"], "konzert": ["concert", "performance"], "tanzen": ["dancing"], "musik": ["music", "musical_instrument", "concert"], "gitarre": ["guitar"], "klavier": ["piano"],
        "stadt": ["cityscape", "street", "skyscraper"], "strasse": ["street"], "brucke": ["bridge"], "schloss": ["castle"], "burg": ["castle"], "museum": ["museum"], "turm": ["tower"], "hochhaus": ["skyscraper"], "haus": ["building"],
        "auto": ["car", "automobile"], "fahrrad": ["bicycle"], "motorrad": ["motorcycle"], "zug": ["train"], "flugzeug": ["airplane"], "flughafen": ["airport", "airplane"],
        "fussball": ["soccer"], "sport": ["sport", "ball", "sports_equipment"], "tennis": ["tennis"], "spielplatz": ["playground", "slide_toy", "swing"], "spielzeug": ["toy"], "baby": ["baby"], "kind": ["child"], "kinder": ["child"], "camping": ["camping", "tent"], "zelt": ["tent"], "buch": ["book"],
    ]
    private static let months = ["januar", "februar", "marz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"]
    private static let weekdays = ["sonntag", "montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag"]
    private static let seasons: [String: Set<Int>] = ["fruhling": [3, 4, 5], "fruhjahr": [3, 4, 5], "sommer": [6, 7, 8], "herbst": [9, 10, 11], "winter": [12, 1, 2]]
    private static let filler: Set<String> = ["mit", "und", "in", "im", "am", "an", "auf", "aus", "vom", "von", "der", "die", "das", "den", "dem", "ein", "eine", "einen", "einem", "bei", "beim", "zeige", "zeig", "mir", "uns", "alle", "bilder", "bild", "fotos", "foto", "wir", "ich", "unser", "unsere", "unserem", "mein", "meine", "jahr", "als", "wo", "waren", "war", "zu", "zum", "zur", "bitte", "momente"]

    static func plain(_ s: String) -> String { s.replacingOccurrences(of: "ß", with: "ss").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "de_DE")).lowercased() }

    static func labels(for word: String) -> [String]? {
        if let hit = words[word] { return hit }
        for ending in ["en", "er", "e", "n", "s"] where word.count > ending.count + 2 && word.hasSuffix(ending) { if let hit = words[String(word.dropLast(ending.count))] { return hit } }
        return nil
    }

    /// Bindewörter bleiben stehen, wenn sie zwischen Inhalten stehen: „Kind auf dem Fahrrad“.
    private static let glue: Set<String> = ["mit", "und", "in", "im", "am", "an", "auf", "aus", "der", "die", "das", "den", "dem", "ein", "eine", "einen", "einem", "einer", "bei", "beim", "vor", "neben", "unter", "uber", "zu"]
    private static let chatter: Set<String> = ["schon", "schone", "schoner", "schonen", "schones", "schonsten", "schonste", "moment", "momenten", "erinnerung", "erinnerungen", "augenblicke", "von", "vom", "wie", "wenn", "gemeinsam", "zusammen", "bitte", "suche", "such", "finde", "find", "mach", "mache", "erstelle", "show", "diashow", "bilder", "meiner", "meinen", "meinem", "unseren", "unserer", "oder", "so", "etwas"]

    static func parse(_ text: String, people: [(id: String, name: String)], places: [(id: String, name: String)], me: (id: String, name: String)? = nil, now: Date = .now) -> SearchFilter {
        var f = SearchFilter()
        let year = Calendar.current.component(.year, from: now)
        var rest = " " + plain(text).replacingOccurrences(of: "[^a-z0-9 -]", with: " ", options: .regularExpression) + " "
        func take(_ phrase: String) -> Bool {
            guard let r = rest.range(of: " \(phrase) ") else { return false }
            rest.replaceSubrange(r, with: " "); return true
        }
        func add(_ title: String, _ symbol: String) { f.terms.append(.init(title: title, symbol: symbol)) }

        for p in people.sorted(by: { $0.name.count > $1.name.count }) {
            let name = plain(p.name), first = name.split(separator: " ").first.map(String.init) ?? name
            if take("ohne " + name) || (first.count > 2 && take("ohne " + first)) { f.without.append(p.id); add("Ohne " + p.name, "eye.slash.fill"); continue }
            if take(name) || take(name + "s") || name.split(separator: " ").first.map({ $0.count > 2 && take(String($0)) }) == true { f.people.append(p.id); add(p.name, "person.fill") }
        }
        for lead in ["zeig mir", "zeige mir", "such mir", "suche mir", "mach mir", "mache mir", "finde mir", "ich will", "ich mochte", "ich suche"] { _ = take(lead) }
        if ["mich", "mir", "ich", "selfie", "selfies"].filter({ take($0) }).isEmpty == false {
            if let me { if !f.people.contains(me.id) { f.people.append(me.id); add(me.name, "person.fill") } } else { f.needsMe = true }
        }
        // „Barcelona, Spanien“ wird über Stadt und Land gefunden.
        var hits: [String: Set<String>] = [:], shown: [String: String] = [:]
        for p in places { for part in p.name.components(separatedBy: ",") { let k = plain(part.trimmingCharacters(in: .whitespaces)); if k.count > 2 { hits[k, default: []].insert(p.id); shown[k] = part.trimmingCharacters(in: .whitespaces) } } }
        for (k, ids) in hits.sorted(by: { ($0.key.count, $0.key) > ($1.key.count, $1.key) }) where take(k) { f.places.formUnion(ids); add(shown[k]!, "mappin.and.ellipse") }

        if let r = rest.range(of: #" (19|20)\d\d (bis|-) (19|20)\d\d "#, options: .regularExpression) {
            let n = rest[r].split(separator: " ").compactMap { Int($0) }
            if n.count == 2, n[0] <= n[1] { f.years.formUnion(n[0]...n[1]); add("\(n[0]) bis \(n[1])", "calendar"); rest.replaceSubrange(r, with: " ") }
        }
        for (phrase, y) in [("letztes jahr", year - 1), ("letzten jahr", year - 1), ("dieses jahr", year), ("diesem jahr", year), ("vorletztes jahr", year - 2)] where take(phrase) { f.years.insert(y); add(String(y), "calendar") }
        for (name, m) in seasons { for lead in ["letzten ", "letzter ", "letztes "] where take(lead + name) {
            f.months = m
            // Der letzte bereits begonnene Sommer, Winter …
            let start = m == [12, 1, 2] ? 12 : m.min()!
            f.years.insert(Calendar.current.component(.month, from: now) >= start ? year : year - 1)
            add(name.capitalized.replacingOccurrences(of: "Fruh", with: "Früh"), "leaf.fill"); add(f.years.first.map(String.init) ?? "", "calendar")
        } }
        if take("heiligabend") { f.days.insert(1224); add("Heiligabend", "gift.fill") }
        if take("weihnachten") { f.days.formUnion([1223, 1224, 1225, 1226]); add("Weihnachten", "gift.fill") }
        if take("silvester") || take("neujahr") { f.days.formUnion([1231, 101]); add("Silvester", "fireworks") }
        if take("heute") { let c = Calendar.current.dateComponents([.month, .day], from: now); f.days.insert(c.month! * 100 + c.day!); add("An diesem Tag", "calendar.badge.clock") }

        var content: Set<String> = []
        for word in rest.split(separator: " ").map(String.init) {
            if let y = Int(word), (1900...year).contains(y) { f.years.insert(y); add(word, "calendar"); continue }
            if let i = months.firstIndex(of: word) { f.months.insert(i + 1); add(["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"][i], "calendar"); continue }
            if let m = seasons[word] { f.months.formUnion(m); add(word.capitalized.replacingOccurrences(of: "Fruh", with: "Früh"), "leaf.fill"); continue }
            if let i = weekdays.firstIndex(where: { word.hasPrefix($0) }) { f.weekdays.insert(i + 1); add(weekdays[i].capitalized, "calendar"); continue }
            if word.hasPrefix("wochenende") { f.weekdays = [1, 7]; add("Wochenende", "calendar"); continue }
            switch word {
            case "video", "videos", "film", "filme": f.onlyVideos = true; add("Videos", "video.fill"); continue
            case "live", "livefoto", "livefotos", "live-foto", "live-fotos", "livebilder", "live-bilder": f.onlyLive = true; add("Live-Fotos", "livephoto"); continue
            case "favorit", "favoriten", "lieblingsbilder": f.onlyFavorites = true; add("Favoriten", "heart.fill"); continue
            case "nacht", "nachts": f.hours = [22, 23, 0, 1, 2, 3, 4]; add("Nachts", "moon.fill"); continue
            case "abend", "abends": f.hours = [18, 19, 20, 21, 22]; add("Abends", "sunset.fill"); continue
            case "morgen", "morgens", "fruh": f.hours = [5, 6, 7, 8, 9]; add("Morgens", "sunrise.fill"); continue
            case "menschen", "personen", "gesichter", "portrat": f.wantsFaces = true; add("Mit Menschen", "person.2.fill"); continue
            case "landschaft", "landschaften": f.wantsFaces = false; f.labels.append(["outdoor", "land", "sky", "mountain", "beach", "forest"]); add("Landschaft", "mountain.2.fill"); continue
            default: break
            }
            if filler.contains(word) || chatter.contains(word) || word.count < 2 { continue }
            content.insert(word)
            if let l = labels(for: word) { f.labels.append(Set(l)); add(word.capitalized, "sparkle.magnifyingglass") } else { f.unknown.append(word) }
        }
        // Die Beschreibung im Original, ohne Namen, Orte, Zeiten und Füllwörter am Rand.
        let words = text.components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-")).inverted).filter { !$0.isEmpty }
        let kept = words.filter { let p = plain($0); return content.contains(p) || glue.contains(p) }
        if let a = kept.firstIndex(where: { content.contains(plain($0)) }), let b = kept.lastIndex(where: { content.contains(plain($0)) }) {
            var out: [String] = []
            for w in kept[a...b] { if glue.contains(plain(w)), let l = out.last, glue.contains(plain(l)), plain(l) == plain(w) { continue }; out.append(w) }
            f.scene = out.joined(separator: " ")
        }
        return f
    }
}
