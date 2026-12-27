import FoundationModels
import Photos
import SwiftUI

@Generable struct GeneratedTitle {
    @Guide(description: "Überschrift mit zwei bis fünf Wörtern, ohne Satzzeichen am Ende")
    var titel: String
}

/// Denkt sich nebenher Shows aus dem aus, was in dieser Mediathek wirklich steckt: Menschen, Orte, Jahre und Themen.
/// Jede Idee wird erst geprüft und nur vorgeschlagen, wenn genug schöne Bilder dahinterstehen.
@MainActor @Observable final class Muse {
    struct Idea: Codable, Identifiable, Equatable {
        /// Beschreibung, die die Suche versteht. Sie bestimmt allein, welche Bilder gezeigt werden.
        let text: String
        var title: String
        var count: Int
        var symbol: String
        var cover: String?
        var id: String { text }
    }

    private(set) var ideas: [Idea] = []
    private(set) var isThinking = false
    private struct Saved: Codable { var day: Int; var hidden: String; var ideas: [Idea] }
    private var day = 0
    /// Wer beim Ausdenken ausgeblendet war. Ändert sich das, gelten die alten Ideen nicht mehr.
    private var hidden = ""
    private var titles: [String: String] = UserDefaults.standard.dictionary(forKey: "ideentitel") as? [String: String] ?? [:]
    private var task: Task<Void, Never>?

    /// Jeden Tag neue Ideen, und sofort neue, wenn sich ändert, wer gezeigt werden darf.
    func think(_ model: AppModel) {
        let now = Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0
        guard model.show.settings.ideas else { task?.cancel(); task = nil; ideas = []; day = 0; return }
        let key = Self.key(model)
        if day == 0, let d = UserDefaults.standard.data(forKey: "ideen"), let s = try? JSONDecoder().decode(Saved.self, from: d), s.day == now, s.hidden == key { ideas = s.ideas; day = now; hidden = key }
        if hidden != key { task?.cancel(); task = nil; ideas = []; day = 0 }
        guard task == nil, day != now || ideas.count < 4 else { return }
        task = Task { await run(model, now); if !Task.isCancelled { task = nil } }
    }

    private static func key(_ model: AppModel) -> String { model.people.hidden.keys.sorted().joined(separator: ",") + (model.people.isStrict ? "!" : "") + model.show.settings.realness.rawValue }
    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(Saved(day: day, hidden: hidden, ideas: ideas)), forKey: "ideen") }

    private func run(_ model: AppModel, _ now: Int) async {
        // Erst in Ruhe starten lassen, die Oberfläche geht vor.
        try? await Task.sleep(for: .seconds(4))
        isThinking = true
        defer { isThinking = false }
        let start = Self.key(model)
        var random = SeededRandom(UInt64(now)), found: [Idea] = []
        for (text, symbol) in Self.drafts(people: model.people.visiblePersons.compactMap(\.name), places: model.discover.places.map { $0.title.components(separatedBy: ",")[0] }.filter { !$0.isEmpty },
                                          years: model.discover.allYears, topics: model.discover.topics.compactMap { if case .topic(let t) = $0.source { t } else { nil } }).shuffled(using: &random).prefix(40) {
            guard !Task.isCancelled, found.count < 8 else { break }
            while model.show.isActive || ShowEngine.isStrained || UIApplication.shared.applicationState != .active { try? await Task.sleep(for: .seconds(10)); if Task.isCancelled { return } }
            let list = await model.find(text).assets, insights = model.index.insights
            if list.count >= 8 { found.append(Idea(text: text, title: titles[text] ?? text, count: list.count, symbol: symbol, cover: list.filter { $0.mediaType == .image }.max { (insights[$0.localIdentifier]?.score ?? 0) < (insights[$1.localIdentifier]?.score ?? 0) }?.localIdentifier)) }
            try? await Task.sleep(for: .milliseconds(250))
        }
        // Hat sich zwischendurch geändert, wer gezeigt werden darf, gilt nichts davon mehr.
        guard !Task.isCancelled, start == Self.key(model) else { return }
        hidden = start; day = now
        withAnimation(.smooth) { ideas = found }
        save()
        for idea in found where titles[idea.text] == nil {
            guard !Task.isCancelled, let better = await Self.name(idea.text), let i = ideas.firstIndex(where: { $0.id == idea.id }) else { continue }
            titles[idea.text] = better
            withAnimation(.smooth) { ideas[i].title = better }
        }
        if titles.count > 300 { titles = [:] }
        UserDefaults.standard.set(titles, forKey: "ideentitel")
        save()
    }

    /// Mögliche Verbindungen, noch ungeprüft.
    nonisolated static func drafts(people: [String], places: [String], years: [Int], topics: [Topic]) -> [(String, String)] {
        let who = people.prefix(6), scenes: [Topic: String] = [.beach: "am Strand", .mountains: "in den Bergen", .snow: "im Schnee", .sunset: "beim Sonnenuntergang", .animals: "mit Tieren", .city: "in der Stadt", .flowers: "mit Blumen", .water: "am See", .food: "beim Essen"]
        var out: [(String, String)] = []
        for p in who {
            for s in ["Sommer", "Winter", "Herbst", "Frühling"] { out.append(("\(p) im \(s)", "person.fill")) }
            for y in years.prefix(8) { out.append(("\(p) \(y)", "person.fill")) }
            for l in places.prefix(5) { out.append(("\(p) in \(l)", "mappin.and.ellipse")) }
            for t in topics { if let s = scenes[t] { out.append(("\(p) \(s)", t.symbol)) } }
            for q in who where q > p { out.append(("\(p) und \(q)", "person.2.fill")) }
        }
        for l in places.prefix(8) { for s in ["Abend", "Sommer", "Winter"] { out.append(("\(l) \(s == "Abend" ? "am" : "im") \(s)", "mappin.and.ellipse")) } }
        for y in years.prefix(12) { for s in ["Sommer", "Herbst", "Winter", "Frühling"] { out.append(("\(s) \(y)", "leaf.fill")) }; out.append(("Weihnachten \(y)", "gift.fill")) }
        for t in topics { if let s = scenes[t] { out.append(("Abends \(s)", t.symbol)); out.append(("Mit Menschen \(s)", t.symbol)) } }
        return out
    }

    /// Eine schönere Überschrift von Apple Intelligence. Namen, Orte und Jahre dürfen dabei nicht erfunden werden.
    private static func name(_ text: String) async -> String? {
        let model = SystemLanguageModel.default
        guard model.isAvailable, model.supportsLocale(Locale(identifier: "de_DE")) else { return nil }
        let job = Task { try await LanguageModelSession(model: model, instructions: "Du gibst einer Sammlung privater Fotos eine warme, schlichte deutsche Überschrift. Verwende nur, was in der Beschreibung steht. Erfinde nichts dazu.")
            .respond(generating: GeneratedTitle.self, options: GenerationOptions(temperature: 0.6, maximumResponseTokens: 40)) { "Beschreibung: \(text)" }.content.titel }
        let timer = Task { try await Task.sleep(for: .seconds(8)); job.cancel() }
        defer { timer.cancel() }
        guard let raw = try? await job.value else { return nil }
        let title = raw.trimmingCharacters(in: CharacterSet(charactersIn: " .!\"„“"))
        return isHonest(title, for: text) ? title : nil
    }

    /// Alles Große und jede Zahl muss aus der Beschreibung stammen oder ein gewöhnliches Wort sein, das nichts behauptet.
    nonisolated static func isHonest(_ title: String, for text: String) -> Bool {
        guard (4...42).contains(title.count), CaptionPrompt.isLovely(Caption(title: title, text: "")) else { return false }
        let known = SearchParser.plain(text).split(separator: " ").map { String($0.prefix(4)) }
        let plain: Set<String> = ["momente", "moment", "zeit", "tage", "tag", "erinnerungen", "erinnerung", "augenblicke", "bilder", "stunden", "gluck", "herz", "lieblingsmomente", "unsere", "unser", "euer", "eure", "die", "der", "das", "ein", "eine", "schone", "schonsten"]
        return title.split(separator: " ").allSatisfy { w in
            let p = SearchParser.plain(String(w)); guard w.first?.isUppercase == true || w.first?.isNumber == true else { return true }
            return known.contains { p.hasPrefix($0) } || plain.contains(p)
        }
    }
}
