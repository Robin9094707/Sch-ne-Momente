import Photos
import SwiftUI

@MainActor @Observable final class PeopleStore {
    enum Phase: Equatable { case idle, loading, scanning, ready, failed(String) }

    private(set) var persons: [Person] = []
    private(set) var phase = Phase.idle
    private(set) var done = 0
    private(set) var total = 0
    private(set) var usesApplePeople = false
    var selection: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "selection") ?? []) {
        didSet { rememberAnchors(); UserDefaults.standard.set(Array(selection), forKey: "selection") }
    }
    var portraits: [String: UIImage] = [:]

    /// Merkt sich benannte und gewählte Personen anhand einzelner Gesichter, denn die Gruppen-IDs
    /// der Analyse können sich ändern, wenn neue Fotos dazukommen.
    private struct Profile: Codable { var name: String?; var anchors: Set<String> }
    private var profiles: [String: Profile] = UserDefaults.standard.data(forKey: "profiles").flatMap { try? JSONDecoder().decode([String: Profile].self, from: $0) } ?? [:]
    private var clusters: [String: FaceScanner.Cluster] = [:]
    private let scanner = FaceScanner()
    private var task: Task<Void, Never>?
    /// Wird aufgerufen, wenn neue Fotos zugeordnet wurden (die laufende Show wächst mit).
    @ObservationIgnored var onGrowth: (() -> Void)?

    var selectedPersons: [Person] { persons.filter { selection.contains($0.id) } }

    func start(source: PeopleSource) {
        task?.cancel()
        task = Task { await run(source) }
    }

    func rescan() {
        task?.cancel()
        let old = task
        task = Task {
            await old?.value
            try? await scanner.reset()
            persons = []; clusters = [:]; portraits = [:]; done = 0
            await run(.analysis)
        }
    }

    private func run(_ source: PeopleSource) async {
        phase = .loading
        if source == .auto {
            let found = await Self.applePeople()
            if Task.isCancelled { return }
            if !found.isEmpty {
                usesApplePeople = true
                persons = found.map { var p = $0; p.name = profiles[p.id]?.name ?? p.name; return p }
                phase = .ready
                return
            }
        }
        usesApplePeople = false
        let cached = await Task.detached { FaceScanner.cached() }.value
        await apply(cached)
        phase = .scanning
        do {
            let all = await PhotoLibrary.all()
            try await scanner.scan(all) { [weak self] update in await self?.receive(update) }
            phase = .ready
        } catch is CancellationError {
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    @concurrent private static func applePeople() async -> [Person] {
        let raw = SMPeopleBridge.persons()
        // Nur verwenden, wenn iOS auch wirklich Fotos zu einer Person herausgibt.
        guard let first = raw.first?["id"] as? String, !SMPeopleBridge.assets(forPersonIdentifier: first).isEmpty else { return [] }
        return raw.compactMap { d in
            guard let id = d["id"] as? String else { return nil }
            let x = d["x"] as? Double ?? 0.5, y = d["y"] as? Double ?? 0.5, s = d["size"] as? Double ?? 0
            return Person(id: id, name: d["name"] as? String, count: d["count"] as? Int ?? 0, keyAsset: d["asset"] as? PHAsset,
                          keyFace: s > 0 ? CGRect(x: x - s / 2, y: y - s / 2, width: s, height: s) : .zero)
        }
    }

    private func receive(_ update: FaceScanner.Update) async {
        done = update.done; total = update.total
        if let c = update.clusters { await apply(c); onGrowth?() }
    }

    private func apply(_ list: [FaceScanner.Cluster]) async {
        guard !list.isEmpty else { return }
        var owner: [String: String] = [:]
        for (id, p) in profiles { for a in p.anchors { owner[a] = id } }
        var result: [String: FaceScanner.Cluster] = [:]
        var used: Set<String> = []
        for cluster in list.sorted(by: { $0.faces.count > $1.faces.count }) {
            var votes: [String: Int] = [:]
            for f in cluster.faces { if let o = owner[f.id] { votes[o, default: 0] += 1 } }
            let known = votes.filter { !used.contains($0.key) }.max { $0.value < $1.value }?.key
            let id = known ?? (profiles[cluster.id] == nil ? cluster.id : cluster.id + "-neu")
            used.insert(id)
            result[id] = cluster
        }
        clusters = result
        let shown = result.filter { Set($0.value.faces.map(\.asset)).count >= 3 || profiles[$0.key] != nil }
        let keys = shown.compactMapValues { $0.faces.max { $0.box.width * $0.box.height < $1.box.width * $1.box.height } }
        let assets = Dictionary(await PhotoLibrary.assets(ids: keys.values.map(\.asset)).map { ($0.localIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
        let old = Dictionary(persons.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        persons = shown.map { id, c in
            let key = keys[id]
            // Bereits gezeigtes Porträt behalten, damit die Auswahl nicht flackert.
            return Person(id: id, name: profiles[id]?.name, count: Set(c.faces.map(\.asset)).count,
                          keyAsset: old[id]?.keyAsset ?? key.flatMap { assets[$0.asset] }, keyFace: old[id]?.keyFace ?? key?.box ?? .zero)
        }.sorted { ($0.name != nil ? 1 : 0, $0.count, $0.id) > ($1.name != nil ? 1 : 0, $1.count, $1.id) }
        rememberAnchors()
    }

    func rename(_ id: String, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        profiles[id, default: Profile(anchors: anchors(id))].name = clean.isEmpty ? nil : clean
        saveProfiles()
        if let i = persons.firstIndex(where: { $0.id == id }) { persons[i].name = clean.isEmpty ? nil : clean }
    }

    private func anchors(_ id: String) -> Set<String> { Set(clusters[id]?.faces.prefix(40).map(\.id) ?? []) }

    private func rememberAnchors() {
        guard !clusters.isEmpty else { return }
        for id in selection where clusters[id] != nil && profiles[id] == nil { profiles[id] = Profile(anchors: anchors(id)) }
        saveProfiles()
    }

    private func saveProfiles() { UserDefaults.standard.set(try? JSONEncoder().encode(profiles), forKey: "profiles") }

    /// - Parameter together: nur Fotos, auf denen alle gewählten Personen zu sehen sind.
    func assets(together: Bool) async -> [PHAsset] {
        let ids = Array(selection)
        if usesApplePeople {
            return await Task.detached {
                let lists = ids.map { SMPeopleBridge.assets(forPersonIdentifier: $0) }
                let sets = lists.map { Set($0.map(\.localIdentifier)) }
                var seen: Set<String> = []
                return lists.joined().filter { a in
                    a.mediaType == .image && !a.mediaSubtypes.contains(.photoScreenshot)
                        && (!together || sets.allSatisfy { $0.contains(a.localIdentifier) }) && seen.insert(a.localIdentifier).inserted
                }
            }.value
        }
        let sets = ids.compactMap { clusters[$0] }.map { Set($0.faces.map(\.asset)) }
        guard let first = sets.first, !together || sets.count == ids.count else { return [] }
        let merged = sets.dropFirst().reduce(first) { together ? $0.intersection($1) : $0.union($1) }
        return await PhotoLibrary.assets(ids: Array(merged))
    }

    func loadPortrait(_ person: Person) async {
        guard portraits[person.id] == nil, let asset = person.keyAsset, let r = await ImageLoader.shared.load(asset, maxPixel: 1000) else { return }
        portraits[person.id] = await PhotoAnalyzer.portrait(r.image, hint: person.keyFace)
    }
}
