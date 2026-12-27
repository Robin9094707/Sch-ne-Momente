import FoundationModels
import NaturalLanguage
import Photos
import SwiftUI

@Generable struct GeneratedVerdict {
    @Guide(description: "true nur, wenn die Beschreibung auf diesem Bild eindeutig zu sehen ist")
    var passt: Bool
}

@Generable struct GeneratedScene {
    @Guide(description: "Was auf dem Foto zu sehen sein soll, in zwei bis sechs Wörtern aus der Beschreibung")
    var motiv: String
}

@Generable struct GeneratedLabels {
    @Guide(description: "Die passenden Bezeichner, wörtlich aus der Liste übernommen, höchstens sechs")
    var bezeichner: [String]
}

/// Sucht in Namen, Orten, Zeiten und Bildinhalten – vollständig auf dem Gerät.
@MainActor @Observable final class SearchService {
    struct Result { var isExact = false; /** Nichts passt eindeutig, das hier kommt der Beschreibung am nächsten. */ var isUnsure = false; var filter = SearchFilter(); var assets: [PHAsset] = []; var clips: [String: Set<Int>] = [:] }
    private(set) var recent: [String] = UserDefaults.standard.stringArray(forKey: "suchen") ?? []
    private var learned: [String: [String]] = [:]
    /// Gemerkte Beschreibungen. Sie füllen sich von selbst mit neuen Fotos.
    private(set) var wishes: [Wish] = UserDefaults.standard.data(forKey: "wuensche").flatMap { try? JSONDecoder().decode([Wish].self, from: $0) } ?? []
    enum Stage: String { case reading = "Ich lese deine Beschreibung", looking = "Ich schaue deine Bilder durch", checking = "Ich prüfe die unsicheren Bilder genau" }
    private(set) var stage: Stage?
    private(set) var stageFraction: Double?
    /// Schon genau geprüfte Bilder je Beschreibung.
    private var verdicts: [String: Bool] = UserDefaults.standard.dictionary(forKey: "geprueft") as? [String: Bool] ?? [:]

    /// Diese Platzhalter will gerade niemand ausfüllen.
    var skipped: Set<String> = []

    func wish(_ id: String) -> Wish? { wishes.first { $0.id == id } }
    func keep(_ w: Wish) {
        if let i = wishes.firstIndex(where: { $0.id == w.id }) { wishes[i] = w } else { wishes.insert(w, at: 0) }
        UserDefaults.standard.set(try? JSONEncoder().encode(wishes), forKey: "wuensche")
    }
    func remove(_ w: Wish) { wishes.removeAll { $0.id == w.id }; UserDefaults.standard.set(try? JSONEncoder().encode(wishes), forKey: "wuensche") }

    func remember(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count > 1 else { return }
        recent = Array(([t] + recent.filter { $0.lowercased() != t.lowercased() }).prefix(8))
        UserDefaults.standard.set(recent, forKey: "suchen")
    }
    func forget() { recent = []; UserDefaults.standard.removeObject(forKey: "suchen") }

    func find(_ text: String, people: PeopleStore, places: [(id: String, name: String)], insights: [String: Insight], clips: [String: [VideoClip]], wish: Wish? = nil, checks: Bool = false) async -> Result {
        // Nur eine bewusste Suche zeigt ihren Fortschritt, nicht das stille Auffrischen der Sammlungen.
        if checks { stage = .reading; stageFraction = nil }
        defer { if checks { stage = nil } }
        var filter = SearchParser.parse(text, people: people.persons.compactMap { p in p.name.map { (p.id, $0) } }, places: places, me: people.me.flatMap { id in people.person(id).map { (id, $0.name ?? "Ich") } },
                                        relations: people.relations, names: Self.names(in: text).filter { !skipped.contains("name:" + SearchParser.plain($0)) })
        // Offene Platzhalter: erst wissen, wer gemeint ist, dann suchen.
        filter.slots.removeAll { skipped.contains($0.key) }
        if !filter.slots.isEmpty { return Result(filter: filter) }
        // Lange Sätze verdichtet Apple Intelligence auf das, was man sehen kann.
        if checks, filter.scene.split(separator: " ").count > 6, let short = await condense(filter.scene) { filter.scene = short }
        // Mit dem Bild-Text-Modell zählt die ganze Beschreibung, nicht nur bekannte Wörter.
        var fits: Set<String>?, open: [String] = []
        if !filter.scene.isEmpty, let q = await MeaningModel.shared.query(filter.scene) {
            if checks { stage = .looking }
            let liked = wish?.liked ?? [], disliked = wish?.disliked ?? []
            let found = await Task.detached { () -> (Set<String>, [String]) in
                let store = VectorStore.shared, all = store.scores(q)
                guard !all.isEmpty else { return ([], []) }
                var (good, open) = Meaning.sort(all)
                // Beispiele zeigen genau das Gemeinte: Ähnliche Bilder kommen dazu oder fallen weg.
                for v in liked.compactMap(store.vector) { good.formUnion(store.scores(v).filter { $0.value > 0.86 }.keys) }
                for v in disliked.compactMap(store.vector) { good.subtract(store.scores(v).filter { $0.value > 0.95 }.keys) }
                good.formUnion(liked); good.subtract(disliked); open.removeAll { good.contains($0) || disliked.contains($0) }
                return (good, open)
            }.value
            fits = found.0; open = found.1
            // Was die Bilderkennung sicher benannt hat, gehört ebenfalls dazu.
            if filter.unknown.isEmpty, !filter.labels.isEmpty { let l = filter.labels; fits!.formUnion(insights.values.lazy.filter { i in l.allSatisfy { !$0.isDisjoint(with: i.tags) } }.map(\.id)); fits!.subtract(disliked) }
            filter.unknown = []; filter.labels = []
            filter.terms.removeAll { $0.symbol == "sparkle.magnifyingglass" }; filter.terms.append(.init(title: filter.scene, symbol: "sparkle.magnifyingglass"))
        }
        var unwanted: Set<String> = []
        for word in filter.withoutScenes { if let q = await MeaningModel.shared.query(word) { unwanted.formUnion(await Task.detached { Meaning.sort(VectorStore.shared.scores(q)).sure }.value) } }
        // Ohne das Modell: Unbekannte Wörter ordnet Apple Intelligence den Motiven zu, die es in dieser Mediathek wirklich gibt.
        if !filter.unknown.isEmpty {
            let tags = Set(insights.values.flatMap(\.tags))
            for word in filter.unknown.prefix(3) {
                if let l = await meaning(of: word, among: tags), !l.isEmpty { filter.labels.append(Set(l)); filter.terms.append(.init(title: word.capitalized, symbol: "apple.intelligence")); filter.unknown.removeAll { $0 == word } }
            }
        }
        guard !filter.isEmpty, !Task.isCancelled else { return Result(filter: filter) }
        var allowed: Set<String>?, parts: [String: Set<Int>] = [:]
        if !filter.people.isEmpty {
            let s = await people.assets(of: filter.people, together: true)
            allowed = Set(s.assets.map(\.localIdentifier)); parts = s.clips
        }
        for group in filter.anyOf {
            let ids = Set(await people.assets(of: group, together: false).assets.map(\.localIdentifier))
            allowed = allowed.map { $0.intersection(ids) } ?? ids
        }
        var banned = unwanted
        if !filter.without.isEmpty { banned.formUnion(await people.assets(of: filter.without, together: false).assets.map(\.localIdentifier)) }
        let f = filter, out = banned, scene = fits, unsure = Set(open)
        var assets = await Task.detached { () -> [PHAsset] in
            await PhotoLibrary.everything().filter { a in
                if out.contains(a.localIdentifier) { return false }
                if let scene, !scene.contains(a.localIdentifier), !unsure.contains(a.localIdentifier) { return false }
                if let allowed, !allowed.contains(a.localIdentifier) { return false }
                let i = insights[a.localIdentifier]
                if i?.isDocument == true { return false }
                let faces = a.mediaType == .video ? clips[a.localIdentifier]?.map(\.faces).max() : i?.faces
                return f.matches(.init(date: a.creationDate, cell: a.location.map(Discover.cell), isFavorite: a.isFavorite, isVideo: a.mediaType == .video, isLive: a.mediaSubtypes.contains(.photoLive), tags: i?.tags ?? [], faces: faces))
            }
        }.value
        var exact = false, unclear = false
        if let scene {
            let rank = Dictionary(uniqueKeysWithValues: open.enumerated().map { ($1, $0) })
            let doubtful = assets.filter { !scene.contains($0.localIdentifier) }.sorted { rank[$0.localIdentifier, default: 0] < rank[$1.localIdentifier, default: 0] }
            var yes: Set<String> = []
            if checks, !doubtful.isEmpty { (yes, exact) = await verify(Array(doubtful.prefix(30)), filter.scene) } else { yes = Set(doubtful.map(\.localIdentifier).filter { verdicts[filter.scene + "|" + $0] == true }) }
            assets = assets.filter { scene.contains($0.localIdentifier) || yes.contains($0.localIdentifier) }
            if checks, !exact, assets.isEmpty, !doubtful.isEmpty { assets = doubtful.prefix(24).reversed(); unclear = true }
        }
        return Result(isExact: exact, isUnsure: unclear, filter: filter, assets: assets, clips: parts)
    }

    /// Vornamen im Satz, auch wenn noch kein Gesicht so heißt.
    static func names(in text: String) -> [String] {
        let tagger = NLTagger(tagSchemes: [.nameType])
        tagger.string = text; tagger.setLanguage(.german, range: text.startIndex..<text.endIndex)
        var out: [String] = []
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType, options: [.omitPunctuation, .omitWhitespace, .joinNames]) { tag, r in
            // Nur dort, wo auch wirklich jemand genannt wird: am Anfang oder nach „mit“, „und“, „von“ …
            let before = SearchParser.plain(String(text[..<r.lowerBound])).split { !$0.isLetter }.last.map(String.init)
            if tag == .personalName, text[r].first?.isUppercase == true, before == nil || ["mit", "und", "von", "ohne", "oder", "freund", "freundin", "bruder", "schwester", "tante", "onkel"].contains(before) { out.append(String(text[r])) }
            return true
        }
        return out
    }

    private func condense(_ scene: String) async -> String? {
        let model = SystemLanguageModel.default
        guard model.isAvailable, model.supportsLocale(Locale(identifier: "de_DE")) else { return nil }
        let job = Task { try await LanguageModelSession(model: model, instructions: "Du kürzt die Beschreibung eines gesuchten Fotos auf das sichtbare Motiv. Verwende nur Wörter aus der Beschreibung. Lass Gefühle und Füllwörter weg.").respond(generating: GeneratedScene.self, options: GenerationOptions(temperature: 0, maximumResponseTokens: 40)) { "Beschreibung: \(scene)" }.content.motiv }
        let timer = Task { try await Task.sleep(for: .seconds(6)); job.cancel() }
        defer { timer.cancel() }
        guard let short = try? await job.value else { return nil }
        // Nichts dazuerfunden? Jedes längere Wort muss schon in der Beschreibung stehen.
        let known = SearchParser.plain(scene), words = SearchParser.plain(short).split(separator: " ")
        return !words.isEmpty && words.allSatisfy { $0.count < 4 || known.contains($0.prefix(4)) } ? short.trimmingCharacters(in: CharacterSet(charactersIn: " .\"")) : nil
    }

    /// Apple Intelligence schaut sich die Zweifelsfälle einzeln an.
    private func verify(_ assets: [PHAsset], _ scene: String) async -> (Set<String>, Bool) {
        let model = SystemLanguageModel.default
        guard model.isAvailable, model.capabilities.contains(.vision), model.supportsLocale(Locale(identifier: "de_DE")) else { return ([], false) }
        stage = .checking
        var yes: Set<String> = []
        let end = Date.now.addingTimeInterval(45)
        for (i, a) in assets.enumerated() {
            stageFraction = Double(i) / Double(assets.count)
            let key = scene + "|" + a.localIdentifier
            if verdicts[key] == nil {
                guard !Task.isCancelled, Date.now < end else { break }
                guard let r = await ImageLoader.shared.load(a, maxPixel: 640, timeout: 5), let cg = r.image.cgImage else { continue }
                let job = Task { try await LanguageModelSession(model: model, instructions: "Du prüfst, ob eine Beschreibung zu einem Foto passt. Sei streng.").respond(generating: GeneratedVerdict.self, options: GenerationOptions(temperature: 0, maximumResponseTokens: 20)) { "Beschreibung: \(scene)"; Attachment(cg) }.content.passt }
                let timer = Task { try await Task.sleep(for: .seconds(8)); job.cancel() }
                defer { timer.cancel() }
                guard let answer = try? await job.value else { continue }
                verdicts[key] = answer
            }
            if verdicts[key] == true { yes.insert(a.localIdentifier) }
        }
        if verdicts.count > 4000 { verdicts = [:] }
        UserDefaults.standard.set(verdicts, forKey: "geprueft")
        return (yes, true)
    }

    /// Bilder, die einem bestimmten Bild ähneln.
    static func similar(to id: String) async -> [String] {
        await Task.detached { VectorStore.shared.vector(id).map { v in VectorStore.shared.scores(v).filter { $0.value > 0.78 }.sorted { $0.value > $1.value }.prefix(120).map(\.key) } ?? [] }.value
    }

    private func meaning(of word: String, among tags: Set<String>) async -> [String]? {
        if let hit = learned[word] { return hit }
        if tags.contains(word) { return [word] }
        let model = SystemLanguageModel.default
        guard model.isAvailable, !tags.isEmpty else { return nil }
        let session = LanguageModelSession(model: model, instructions: "Du ordnest ein deutsches Suchwort englischen Bildmotiven zu. Wähle nur Motive, die wirklich dasselbe meinen. Passt keines, gib eine leere Liste zurück.")
        let list = tags.sorted().prefix(220).joined(separator: ", ")
        let job = Task { try await session.respond(generating: GeneratedLabels.self, options: GenerationOptions(temperature: 0, maximumResponseTokens: 100)) { "Suchwort: \(word)\nMotive: \(list)" }.content.bezeichner }
        let timer = Task { try await Task.sleep(for: .seconds(6)); job.cancel() }
        defer { timer.cancel() }
        guard let answer = try? await job.value else { return nil }
        let valid = answer.filter(tags.contains)
        learned[word] = valid
        return valid
    }
}
