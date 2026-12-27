import Photos
import SwiftUI

@MainActor @Observable final class AppModel {
    static let shared = AppModel()

    enum Tab: Hashable { case today, people, discover, settings, search }

    let index = IndexCenter()
    let people = PeopleStore()
    let discover = Discover()
    let search = SearchService()
    let film = FilmMaker()
    let muse = Muse()
    let origins = OriginStore()
    let viewer = Viewer()
    let away = AwayPlayer()
    private var pausedForViewer = false
    private var awayTask: Task<Void, Never>?
    let show: ShowEngine
    var tab = Tab.today
    var access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    var together = UserDefaults.standard.bool(forKey: "together") { didSet { UserDefaults.standard.set(together, forKey: "together") } }
    /// Zusätzlich zur Auswahl: nur Bilder, auf denen sonst niemand ist.
    var solo = UserDefaults.standard.bool(forKey: "solo") { didSet { UserDefaults.standard.set(solo, forKey: "solo") } }
    private(set) var veil = Veil()
    /// Zählt hoch, sobald sich ändert, was gezeigt werden darf.
    private(set) var veilRevision = 0
    @ObservationIgnored private var veilTask: Task<Void, Never>?
    var isPreparing = false
    /// Mit Fernseher lässt sich die Fernbedienung einklappen, die Show läuft dort weiter.
    var isRemoteHidden = false
    struct Choice: Identifiable { let source: ShowSource; let title: String; var id: String { source.key } }
    /// Schon begonnene Show: erst fragen, ob weiter oder von vorne.
    var choice: Choice?
    private var hasBegun = false
    /// Auflösung des Fernsehers, sobald einer per AirPlay oder Kabel verbunden ist.
    var tv: CGSize? { didSet { updateCanvas(); if oldValue == nil, tv != nil { renewAway() }; if tv == nil { isRemoteHidden = false } } }
    @ObservationIgnored var deviceCanvas = CGSize(width: 1206, height: 2622) { didSet { updateCanvas() } }

    private init() {
        show = ShowEngine(index: index)
        index.settings = { [show] in show.settings }
        index.isShowing = { [show] in show.isActive }
        index.onClusters = { [people] in await people.receive($0) }
        show.namesOn = { [people] in await people.names(on: $0) }
        show.placeNames = { [discover] in discover.places.map { $0.title.components(separatedBy: ",")[0] }.filter { !$0.isEmpty } }
        NowPlaying.shared.connect(show, away: away)
        away.isAllowed = { [weak self] a in self.map { $0.allows(a) && !$0.show.sessions.blocked.contains(a.localIdentifier) } ?? false }
        viewer.onOpen = { [weak self] open in
            guard let show = self?.show, show.isActive else { return }
            if open { if !show.isPaused { show.togglePause(); self?.pausedForViewer = true } } else if self?.pausedForViewer == true { self?.pausedForViewer = false; if show.isPaused { show.togglePause() } }
        }
        people.onGrowth = { [weak self] in
            guard let self, let source = self.show.session?.source else { return }
            if case .people = source {} else if self.people.hidden.isEmpty { return }
            Task { let s = await self.assets(of: source); self.show.extend(s.assets, clips: s.clips) }
        }
        people.onVeil = { [weak self] in
            guard let self else { return }
            self.veilTask?.cancel()
            self.veilTask = Task { await self.refreshVeil() }
        }
        show.isAllowed = { [weak self] a in self.map { $0.allows(a) && !$0.show.sessions.blocked.contains(a.localIdentifier) } ?? false }
        origins.onChange = { [weak self] in self?.originsChanged() }
        show.onRealness = { [weak self] in self?.originsChanged() }
        show.knownNames = { [people] in Array(Set(people.visiblePersons.compactMap(\.name))) }
        show.facts = { [discover] in
            let n = discover.numbers, year = n.first.map { Calendar.current.component(.year, from: $0) }
            return [n.photos > 0 ? Fact(value: n.photos, label: "Bilder") : nil, n.placeCount > 2 ? Fact(value: n.placeCount, label: "Orte") : nil,
                    n.tripCount > 1 ? Fact(value: n.tripCount, label: "Reisen") : nil, year.map { Fact(value: $0, label: "seit") }].compactMap { $0 }
        }
        show.portraitPhotos = { [weak self] in await self?.portraitPhotos(skipping: $0) }
        BackgroundWork.shared.nightJob = { [weak self] in await self?.begin(); await self?.index.finishOvernight() }
    }

    // MARK: Ausgeblendete Menschen

    /// Die eine Regel für alles, was gezeigt wird: Shows, Suche, Titelbilder, Filme und Erinnerungen.
    func allows(_ a: PHAsset) -> Bool {
        guard veil.isActive || people.hidden.isEmpty else { return false }
        return veil.allows(a.localIdentifier, faces: faces(a))
    }

    private func faces(_ a: PHAsset) -> Int? {
        a.mediaType == .video ? index.clips[a.localIdentifier].map { $0.map(\.faces).max() ?? 0 } : index.insights[a.localIdentifier]?.faces
    }

    /// Ausgeblendete Menschen und die Herkunft der Bilder in einer Regel.
    private func currentVeil() async -> Veil {
        var v = await people.veil()
        v.screens = origins.screens; v.real = origins.real(show.settings.realness)
        return v
    }

    private func originsChanged() {
        veilTask?.cancel()
        veilTask = Task {
            await refreshVeil(force: true)
            // Kommen nach und nach echte Bilder dazu, wächst auch die laufende Show mit.
            if !Task.isCancelled, let source = show.session?.source { let s = await assets(of: source); show.extend(s.assets, clips: s.clips) }
        }
    }

    private func refreshVeil(force: Bool = false) async {
        let fresh = await currentVeil()
        guard !Task.isCancelled else { return }
        let matters = fresh.isActive || veil.isActive || fresh != veil || force
        veil = fresh
        guard matters else { return }
        veilRevision += 1
        show.purge()
        // Auch ein vorbereiteter Film darf die Person nicht mehr zeigen.
        away.check(); renewAway()
        await refreshDiscover()
        muse.think(self)
    }

    func refreshDiscover() async {
        // Titelbilder erst zeigen, wenn feststeht, wer darauf sein darf.
        veil = await currentVeil()
        await discover.refresh(index.insights, veil: veil, revision: veilRevision, faces: index.clips.mapValues { $0.map(\.faces).max() ?? 0 })
    }

    /// Bilder, auf denen nur ein bestimmter bekannter Mensch zu sehen ist.
    private func portraitPhotos(skipping: Set<String>) async -> (id: String, name: String, assets: [PHAsset])? {
        var list = people.visiblePersons.filter { $0.name != nil }
        if case .people(let ids, _, _)? = show.session?.source { list = people.visiblePersons.filter { ids.contains($0.id) } }
        // Wer gerade erst dran war, macht Platz für andere.
        let others = list.filter { !skipping.contains($0.id) }
        for p in (others.isEmpty ? list : others).shuffled().prefix(3) {
            let found = await people.assets(of: [p.id], together: false).assets.filter { $0.mediaType == .image && $0.creationDate != nil && allows($0) && index.insights[$0.localIdentifier]?.faces == 1 }
            if found.count >= 3 { return (p.id, p.name ?? "", found) }
        }
        return nil
    }

    private func updateCanvas() { show.canvas = tv ?? deviceCanvas }

    func requestAccess() async {
        access = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        await begin()
    }

    func begin() async {
        guard access == .authorized || access == .limited, !hasBegun else { return }
        hasBegun = true
        let clusters = await index.load()
        await origins.load()
        Task { await refreshDiscover() }
        index.start(needsFaces: await people.load(show.settings.peopleSource, cached: clusters))
        origins.check()
        if show.settings.reminders { await Reminders.schedule(true) }
    }

    func changePeopleSource() {
        Task { index.start(needsFaces: await people.load(show.settings.peopleSource, cached: await index.load())) }
    }

    func reindex() {
        Task {
            await index.reset()
            people.clear()
            index.start(needsFaces: await people.load(show.settings.peopleSource, cached: []))
        }
    }

    func becameActive() {
        access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        show.captions.gemma.finishPending()
        if resumesAfterAway { resumesAfterAway = false; away.stop(); if show.isActive, show.isPaused { show.togglePause() } }
        renewAway()
        Task { await begin(); origins.check(); index.resumeIfNeeded(); people.refreshPresence() }
    }

    private var resumesAfterAway = false

    private var awayShow: (id: String, title: String, assets: [PHAsset])?
    private var awayFor: String?

    /// Bereitet nebenher einen Film vor, der übernimmt, wenn man die App während der Show verlässt.
    private func renewAway() {
        guard let s = awayShow, tv != nil, show.isActive, show.settings.keepPlaying, away.state != .playing else { return }
        if awayFor == s.id, away.isReady || away.isPreparing { return }
        awayTask?.cancel()
        awayTask = Task {
            // Erst die Show in Ruhe anlaufen lassen.
            try? await Task.sleep(for: .seconds(25))
            guard !Task.isCancelled, show.isActive, tv != nil, !ShowEngine.isStrained, away.state != .playing else { return }
            awayFor = s.id
            away.prepare(s.assets, title: s.title, insights: index.insights, minutes: 5, volume: show.settings.music == .off ? 0 : show.settings.volume, gentle: true)
        }
    }

    func enteredBackground() {
        awayTask?.cancel(); away.interrupt()
        if tv != nil, show.isActive, !show.isPaused, show.settings.keepPlaying, away.isReady, awayFor == awayShow?.id, away.state != .playing { away.play(); if away.state == .playing { show.togglePause(); resumesAfterAway = true } }
        show.captions.cancel()
        Task { await show.sessions.save(); await show.captions.gemma.unload() }
        if index.isWorking { BackgroundWork.shared.scheduleNight() }
    }

    // MARK: Wiedergabe

    var peopleSource: ShowSource { .people(Array(people.selection), together: together && people.selection.count > 1, solo: solo ? true : nil) }

    var peopleTitle: String {
        let chosen = people.selectedPersons, names = chosen.compactMap(\.name)
        if !names.isEmpty, names.count == chosen.count, names.count <= 3 { return names.formatted(.list(type: .and).locale(Locale(identifier: "de_DE"))) }
        return chosen.count == 1 ? "Ein Lieblingsmensch" : "\(chosen.count) Lieblingsmenschen"
    }

    func open(_ source: ShowSource, title: String) {
        if let s = show.sessions.session(for: source), !s.seen.isEmpty, s.fraction < 1 { choice = Choice(source: source, title: title) }
        else { Task { await play(source, title: title) } }
    }

    /// - Parameter fresh: von vorne beginnen, statt an der letzten Stelle weiterzumachen.
    func play(_ source: ShowSource, title: String, fresh: Bool = false, program: Program? = nil) async {
        guard !isPreparing else { return }
        // „ganz ruhig“ oder „eine halbe Stunde“ in der Beschreibung führt Regie.
        let words: String? = switch source { case .search(let t): t; case .wish(let id): search.wish(id)?.text; default: nil }
        let hint = words.map { SearchParser.parse($0, people: [], places: []) }, program = program ?? hint?.program
        // Eine Stimmung gilt für den laufenden Abend, nicht für die nächste Show.
        if let program { show.program = program } else if !show.isActive { show.program = nil }
        isPreparing = true
        defer { isPreparing = false }
        isRemoteHidden = false
        let found = await assets(of: source)
        var session = show.sessions.session(for: source) ?? ShowSession(source: source, title: title)
        if !title.isEmpty { session.title = title }
        if fresh || session.fraction >= 1 { session.restart() }
        let cover = found.assets.filter { $0.mediaType == .image }.max { (index.insights[$0.localIdentifier]?.score ?? 0) < (index.insights[$1.localIdentifier]?.score ?? 0) }
        away.stop()
        show.start(found.assets, clips: found.clips, session: session, cover: cover)
        if let m = hint?.minutes, show.isActive { show.setTimer(minutes: m) }
        // Ein Film gehört immer zu genau einer Show.
        if awayShow?.id != "\(source)" { away.discard() }
        awayShow = ("\(source)", session.title, found.assets); renewAway()
    }

    /// Alles, was zu einer Quelle gehört, älteste zuerst.
    func assets(of source: ShowSource) async -> PeopleStore.Selection {
        var found = PeopleStore.Selection()
        switch source {
        case .people(let ids, let together, let solo):
            found = await people.assets(of: ids, together: together)
            if solo == true {
                let who = await people.presence(), wanted = ids.reduce(into: Set<String>()) { $0.formUnion(people.group($1)) }
                found.assets = found.assets.filter { a in
                    let on = who[a.localIdentifier] ?? []
                    return on.isSubset(of: wanted) && (faces(a) ?? (people.usesApplePeople ? 0 : 99)) <= on.count
                }
            }
        case .search(let text):
            let r = await find(text)
            found.assets = r.assets; found.clips = r.clips
        case .wish(let id):
            guard let w = search.wish(id) else { break }
            let r = await find(w.text, wish: w)
            found.assets = r.assets; found.clips = r.clips
        case .album(let id): found.assets = await PhotoLibrary.album(id)
        case .picked(let ids): found.assets = await PhotoLibrary.assets(ids: ids)
        default:
            let insights = index.insights
            found.assets = await Task.detached { await PhotoLibrary.everything().filter { Discover.matches($0, source, insights) } }.value
        }
        veil = await currentVeil()
        found.assets = found.assets.filter(allows)
        found.assets.sort { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }
        return found
    }

    func find(_ text: String, wish: Wish? = nil, checks: Bool = false) async -> SearchService.Result {
        var r = await search.find(text, people: people, places: discover.places.filter { !$0.title.isEmpty }.compactMap { p in if case .place(let id) = p.source { (id, p.title) } else { nil } }, insights: index.insights, clips: index.clips, wish: wish, checks: checks)
        veil = await currentVeil(); r.assets = r.assets.filter(allows)
        // „nur wir zwei“: Niemand sonst darf im Bild sein.
        let named = Set(r.filter.people)
        if r.filter.isPrivate, !named.isEmpty {
            let who = await people.presence(), wanted = named.reduce(into: Set<String>()) { $0.formUnion(people.group($1)) }
            r.assets = r.assets.filter { a in let on = who[a.localIdentifier] ?? []; return on.isSubset(of: wanted) && (faces(a) ?? (people.usesApplePeople ? 0 : 99)) <= max(on.count, named.count) }
        }
        return r
    }

    /// Irgendetwas Schönes, ohne lange zu überlegen.
    func surprise() {
        let list = (discover.trips + discover.topics + discover.places + discover.years).filter { !$0.title.isEmpty }
        if let c = list.randomElement() { Task { await play(c.source, title: c.title, fresh: true) } } else { Task { await play(.all, title: "Alle Momente") } }
    }
}
