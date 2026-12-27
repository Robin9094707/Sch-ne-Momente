import Photos
import SwiftUI

@MainActor @Observable final class PeopleStore {
    enum Phase: Equatable { case idle, loading, ready }

    private(set) var persons: [Person] = []
    private(set) var phase = Phase.idle
    private(set) var usesApplePeople = false
    var selection: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "selection") ?? []) {
        didSet { rememberAnchors(); UserDefaults.standard.set(Array(selection), forKey: "selection") }
    }
    /// Diese Menschen werden nirgends gezeigt. Gemerkt werden auch die Namen, falls sich die Kennung ändert.
    private(set) var hidden: [String: String] = UserDefaults.standard.dictionary(forKey: "ausgeblendet") as? [String: String] ?? [:]
    var isStrict = UserDefaults.standard.bool(forKey: "ausblendenStreng") { didSet { UserDefaults.standard.set(isStrict, forKey: "ausblendenStreng"); changedVeil() } }
    @ObservationIgnored var onVeil: (() -> Void)?
    @ObservationIgnored private var cachedVeil: Veil?
    @ObservationIgnored private var applePresent: [String: Set<String>]?
    var portraits: [String: UIImage] = [:]

    /// Merkt sich benannte und gewählte Personen anhand einzelner Gesichter, denn die Gruppen-IDs
    /// der Analyse können sich ändern, wenn neue Fotos dazukommen.
    private struct Profile: Codable { var name: String?; var anchors: Set<String> }
    private var profiles: [String: Profile] = UserDefaults.standard.data(forKey: "profiles").flatMap { try? JSONDecoder().decode([String: Profile].self, from: $0) } ?? [:]
    private var clusters: [String: Indexer.Cluster] = [:]
    /// Welche Personen auf welchem Foto oder Videoausschnitt sind (nur eigene Analyse).
    private var present: [String: Set<String>] = [:]
    /// Wird aufgerufen, wenn neue Fotos zugeordnet wurden (die laufende Show wächst mit).
    @ObservationIgnored var onGrowth: (() -> Void)?

    /// Von Hand zugeordnet, wenn die Erkennung jemanden übersehen hat: Bild → Personen.
    private(set) var tagged: [String: Set<String>] = UserDefaults.standard.data(forKey: "zugeordnet").flatMap { try? JSONDecoder().decode([String: Set<String>].self, from: $0) } ?? [:]
    /// „Das bin ich“, damit „mit mir“ verstanden wird.
    var me: String? = UserDefaults.standard.string(forKey: "ich") { didSet { UserDefaults.standard.set(me, forKey: "ich"); if let me, profiles[me] == nil, clusters[me] != nil { profiles[me] = Profile(anchors: anchors(me)); saveProfiles() } } }

    /// Wer „Mama“, „mein Bruder“ oder ein noch namenloser „Mia“ ist: Schlüssel → Personen.
    private(set) var relations: [String: [String]] = UserDefaults.standard.dictionary(forKey: "beziehungen") as? [String: [String]] ?? [:]

    func relate(_ slot: String, to ids: [String]) {
        relations[slot] = ids.isEmpty ? nil : ids
        UserDefaults.standard.set(relations, forKey: "beziehungen")
        // „Wer ist Mia?“ beantwortet auch, wie dieses Gesicht heißt.
        if slot.hasPrefix("name:"), ids.count == 1, let p = person(ids[0]), p.name == nil { rename(p.id, to: String(slot.dropFirst(5)).capitalized) }
        rememberAnchors()
    }
    /// Welche Rolle jemand hat, zum Anzeigen.
    func role(of id: String) -> String? { relations.first { $0.value.count == 1 && $0.value[0] == id && Relation.title($0.key) != nil }.flatMap { Relation.title($0.key) } }

    func tag(_ asset: String, as person: Person, _ on: Bool = true) {
        if on { tagged[asset, default: []].insert(person.id) } else { tagged[asset]?.remove(person.id); if tagged[asset]?.isEmpty == true { tagged[asset] = nil } }
        UserDefaults.standard.set(try? JSONEncoder().encode(tagged), forKey: "zugeordnet")
        changedVeil()
    }

    struct Face: Identifiable { let id: Int; let box: CGRect; var person: Person? }

    /// Alle Gesichter eines Bildes und wem sie gehören. `boxes` hat den Ursprung oben links.
    func faces(in asset: PHAsset, boxes: [CGRect]) async -> [Face] {
        var known: [(String, CGRect)] = []
        if usesApplePeople {
            known = await Task.detached { SMPeopleBridge.faces(in: asset).compactMap { d in
                guard let id = d["id"] as? String, let x = d["x"] as? Double, let y = d["y"] as? Double, let s = d["size"] as? Double, s > 0 else { return nil }
                return (id, CGRect(x: x - s / 2, y: y - s / 2, width: s, height: s))
            } }.value
        } else { for id in present[asset.localIdentifier] ?? [] { for f in clusters[id]?.faces ?? [] where f.asset == asset.localIdentifier { known.append((id, f.box)) } } }
        func near(_ a: CGRect, _ b: CGRect) -> CGFloat { [b, b.flipped].map { let i = a.intersection($0); return i.isNull ? 0 : i.width * i.height / max(0.0001, min(a.width * a.height, $0.width * $0.height)) }.max()! }
        var out = boxes.enumerated().map { i, b in Face(id: i, box: b) }, taken: Set<Int> = []
        for (id, box) in known {
            guard let p = person(id) else { continue }
            if let i = out.indices.filter({ !taken.contains($0) }).max(by: { near(out[$0].box, box) < near(out[$1].box, box) }), near(out[i].box, box) > 0.25 { out[i].person = p; taken.insert(i) }
        }
        return out
    }

    /// Auch seltene Gesichter, die noch nicht in der Übersicht stehen.
    func person(_ id: String) -> Person? {
        persons.first { $0.id == id } ?? clusters[id].map { c in Person(id: id, name: profiles[id]?.name, count: Set(c.faces.map(\.asset)).count, keyAsset: nil, keyFace: c.faces.first?.box ?? .zero) }
    }

    func isHidden(_ p: Person) -> Bool { hidden[p.id] != nil || p.name.map { n in hidden.values.contains { !$0.isEmpty && $0.lowercased() == n.lowercased() } } ?? false }
    var hiddenPersons: [Person] { persons.filter(isHidden) }
    var visiblePersons: [Person] { persons.filter { !isHidden($0) } }

    func setHidden(_ p: Person, _ on: Bool) {
        if on { hidden[p.id] = p.name ?? "" } else { hidden = hidden.filter { $0.key != p.id && (p.name == nil || $0.value.lowercased() != p.name!.lowercased()) } }
        UserDefaults.standard.set(hidden, forKey: "ausgeblendet")
        if on { for q in persons where isHidden(q) { selection.remove(q.id) } }
        rememberAnchors()
        changedVeil()
    }

    private func changedVeil() { cachedVeil = nil; onVeil?() }

    /// Dieselbe Person kann mehrfach erkannt worden sein. Gleicher Name heißt: gehört zusammen.
    func group(_ id: String) -> Set<String> {
        guard !usesApplePeople, let n = persons.first(where: { $0.id == id })?.name?.lowercased() else { return [id] }
        return Set(persons.filter { $0.name?.lowercased() == n }.map(\.id)).union([id])
    }

    /// Wer auf welchem Bild erkannt wurde.
    func presence() async -> [String: Set<String>] {
        func whole(_ m: [String: Set<String>]) -> [String: Set<String>] { tagged.isEmpty ? m : m.merging(tagged) { $0.union($1) } }
        guard usesApplePeople else { return whole(present) }
        if let applePresent { return whole(applePresent) }
        let ids = Set(persons.map(\.id)).union(hidden.keys)
        let map = await Task.detached {
            var out: [String: Set<String>] = [:]
            for id in ids { for a in SMPeopleBridge.assets(forPersonIdentifier: id) { out[a.localIdentifier, default: []].insert(id) } }
            return out
        }.value
        applePresent = map
        return whole(map)
    }

    /// Neue Fotos könnten inzwischen zugeordnet worden sein.
    func refreshPresence() { if usesApplePeople, !hidden.isEmpty { applePresent = nil; changedVeil() } }

    func veil() async -> Veil {
        guard !hidden.isEmpty else { return Veil() }
        for _ in 0..<600 where phase != .ready { try? await Task.sleep(for: .milliseconds(100)) }
        // Ohne Personendaten ist nichts sicher.
        guard phase == .ready else { return Veil(isActive: true, needsCheck: true) }
        if let cachedVeil { return cachedVeil }
        let map = await presence(), bad = Set(hidden.keys).union(hiddenPersons.map(\.id))
        let v = Veil(isActive: true, blocked: Set(map.filter { !$0.value.isDisjoint(with: bad) }.keys), known: map.mapValues(\.count), needsCheck: !usesApplePeople, isStrict: isStrict)
        cachedVeil = v
        return v
    }

    func persons(on assets: [PHAsset]) async -> [Person] {
        var ids: Set<String> = []
        if usesApplePeople { ids = await Task.detached { Set(assets.flatMap { SMPeopleBridge.personIdentifiers(in: $0) }) }.value } else { for a in assets { ids.formUnion(present[a.localIdentifier] ?? []) } }
        for a in assets { ids.formUnion(tagged[a.localIdentifier] ?? []) }
        return persons.filter { ids.contains($0.id) }
    }

    var selectedPersons: [Person] { persons.filter { selection.contains($0.id) } }

    /// - Returns: ob die App Gesichter selbst suchen muss.
    func load(_ source: PeopleSource, cached: [Indexer.Cluster]) async -> Bool {
        phase = .loading
        defer { phase = .ready; changedVeil() }
        applePresent = nil
        usesApplePeople = false
        if source == .auto {
            let found = await Self.applePeople()
            if !found.isEmpty {
                usesApplePeople = true
                persons = found.map { var p = $0; p.name = profiles[p.id]?.name ?? p.name; return p }
                return false
            }
        }
        await apply(cached)
        return true
    }

    func clear() { persons = []; clusters = [:]; present = [:]; portraits = [:] }

    func receive(_ list: [Indexer.Cluster]) async { await apply(list); changedVeil(); onGrowth?() }

    /// Namen der Menschen auf diesen Fotos, soweit bekannt.
    func names(on slide: [PHAsset]) async -> [String] {
        let known = Dictionary(persons.compactMap { p in p.name.map { (p.id, $0) } }, uniquingKeysWith: { a, _ in a })
        guard !known.isEmpty else { return [] }
        var ids: [String] = []
        if usesApplePeople {
            ids = await Task.detached { slide.flatMap { SMPeopleBridge.personIdentifiers(in: $0) } }.value
        } else {
            for a in slide { ids += present[a.localIdentifier] ?? [] }
        }
        var seen: Set<String> = []
        return ids.compactMap { known[$0] }.filter { seen.insert($0).inserted }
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

    private func apply(_ list: [Indexer.Cluster]) async {
        guard !list.isEmpty else { return }
        var owner: [String: String] = [:]
        for (id, p) in profiles { for a in p.anchors { owner[a] = id } }
        var result: [String: Indexer.Cluster] = [:]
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
        present = [:]
        for (id, c) in result { for f in c.faces { present[f.asset, default: []].insert(id); present[VideoClip.split(f.asset).asset, default: []].insert(id) } }
        let shown = result.filter { Set($0.value.faces.map(\.asset)).count >= 3 || profiles[$0.key] != nil }
        let keys = shown.compactMapValues { c in (c.faces.contains { !$0.asset.contains("#") } ? c.faces.filter { !$0.asset.contains("#") } : c.faces).max { $0.box.width * $0.box.height < $1.box.width * $1.box.height } }
        let assets = Dictionary(await PhotoLibrary.assets(ids: keys.values.map { VideoClip.split($0.asset).asset }).map { ($0.localIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
        let old = Dictionary(persons.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        persons = shown.map { id, c in
            let key = keys[id]
            // Bereits gezeigtes Porträt behalten, damit die Auswahl nicht flackert.
            return Person(id: id, name: profiles[id]?.name, count: Set(c.faces.map(\.asset)).count,
                          keyAsset: old[id]?.keyAsset ?? key.flatMap { assets[VideoClip.split($0.asset).asset] }, keyFace: old[id]?.keyFace ?? key?.box ?? .zero)
        }.sorted { ($0.name != nil ? 1 : 0, $0.count, $0.id) > ($1.name != nil ? 1 : 0, $1.count, $1.id) }
        rememberAnchors()
    }

    func rename(_ id: String, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        profiles[id, default: Profile(anchors: anchors(id))].name = clean.isEmpty ? nil : clean
        saveProfiles()
        if let i = persons.firstIndex(where: { $0.id == id }) { persons[i].name = clean.isEmpty ? nil : clean }
        if hidden[id] != nil { hidden[id] = clean; UserDefaults.standard.set(hidden, forKey: "ausgeblendet") }
        if !hidden.isEmpty { changedVeil() }
    }

    private func anchors(_ id: String) -> Set<String> { Set(clusters[id]?.faces.prefix(40).map(\.id) ?? []) }

    private func rememberAnchors() {
        guard !clusters.isEmpty else { return }
        for id in selection.union(hidden.keys).union([me].compactMap { $0 }).union(relations.values.joined()) where clusters[id] != nil && profiles[id] == nil { profiles[id] = Profile(anchors: anchors(id)) }
        saveProfiles()
    }

    private func saveProfiles() { UserDefaults.standard.set(try? JSONEncoder().encode(profiles), forKey: "profiles") }

    struct Selection { var assets: [PHAsset] = []; /* Passende Ausschnitte je Video, nur bei eigener Analyse */ var clips: [String: Set<Int>] = [:] }

    /// - Parameter together: nur Fotos, auf denen alle gewählten Personen zu sehen sind.
    func assets(of ids: [String], together: Bool) async -> Selection {
        if usesApplePeople {
            return Selection(assets: await Task.detached {
                let lists = ids.map { SMPeopleBridge.assets(forPersonIdentifier: $0) }
                let sets = lists.map { Set($0.map(\.localIdentifier)) }
                var seen: Set<String> = []
                return lists.joined().filter { a in
                    !a.mediaSubtypes.contains(.photoScreenshot)
                        && (!together || sets.allSatisfy { $0.contains(a.localIdentifier) }) && seen.insert(a.localIdentifier).inserted
                }
            }.value)
        }
        let sets = ids.map { id in group(id).compactMap { clusters[$0] }.reduce(into: Set<String>()) { $0.formUnion($1.faces.map(\.asset)) } }.filter { !$0.isEmpty }
        guard let first = sets.first, !together || sets.count == ids.count else { return Selection() }
        let merged = sets.dropFirst().reduce(first) { together ? $0.intersection($1) : $0.union($1) }
        var out = Selection(), plain: Set<String> = []
        for id in merged {
            let part = VideoClip.split(id)
            plain.insert(part.asset)
            if let n = part.clip { out.clips[part.asset, default: []].insert(n) }
        }
        out.assets = await PhotoLibrary.assets(ids: Array(plain))
        return out
    }

    func loadPortrait(_ person: Person) async {
        guard portraits[person.id] == nil, let asset = person.keyAsset, let r = await ImageLoader.shared.load(asset, maxPixel: 1000) else { return }
        portraits[person.id] = await PhotoAnalyzer.portrait(r.image, hint: person.keyFace)
    }
}
