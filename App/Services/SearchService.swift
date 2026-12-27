import FoundationModels
import Photos
import SwiftUI

@Generable struct GeneratedLabels {
    @Guide(description: "Die passenden Bezeichner, wörtlich aus der Liste übernommen, höchstens sechs")
    var bezeichner: [String]
}

/// Sucht in Namen, Orten, Zeiten und Bildinhalten – vollständig auf dem Gerät.
@MainActor @Observable final class SearchService {
    struct Result { var filter = SearchFilter(); var assets: [PHAsset] = []; var clips: [String: Set<Int>] = [:] }
    private(set) var recent: [String] = UserDefaults.standard.stringArray(forKey: "suchen") ?? []
    private var learned: [String: [String]] = [:]

    func remember(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count > 1 else { return }
        recent = Array(([t] + recent.filter { $0.lowercased() != t.lowercased() }).prefix(8))
        UserDefaults.standard.set(recent, forKey: "suchen")
    }
    func forget() { recent = []; UserDefaults.standard.removeObject(forKey: "suchen") }

    func find(_ text: String, people: PeopleStore, places: [(id: String, name: String)], insights: [String: Insight], clips: [String: [VideoClip]]) async -> Result {
        var filter = SearchParser.parse(text, people: people.persons.compactMap { p in p.name.map { (p.id, $0) } }, places: places)
        // Unbekannte Wörter ordnet Apple Intelligence den Motiven zu, die es in dieser Mediathek wirklich gibt.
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
        var banned: Set<String> = []
        if !filter.without.isEmpty { banned = Set(await people.assets(of: filter.without, together: false).assets.map(\.localIdentifier)) }
        let f = filter, out = banned
        let assets = await Task.detached { () -> [PHAsset] in
            await PhotoLibrary.everything().filter { a in
                if out.contains(a.localIdentifier) { return false }
                if let allowed, !allowed.contains(a.localIdentifier) { return false }
                let i = insights[a.localIdentifier]
                if i?.isDocument == true { return false }
                let faces = a.mediaType == .video ? clips[a.localIdentifier]?.map(\.faces).max() : i?.faces
                return f.matches(.init(date: a.creationDate, cell: a.location.map(Discover.cell), isFavorite: a.isFavorite, isVideo: a.mediaType == .video, tags: i?.tags ?? [], faces: faces))
            }
        }.value
        return Result(filter: filter, assets: assets, clips: parts)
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
