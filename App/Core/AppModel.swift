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
    let show: ShowEngine
    var tab = Tab.today
    var access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    var together = UserDefaults.standard.bool(forKey: "together") { didSet { UserDefaults.standard.set(together, forKey: "together") } }
    var isPreparing = false
    /// Mit Fernseher lässt sich die Fernbedienung einklappen, die Show läuft dort weiter.
    var isRemoteHidden = false
    struct Choice: Identifiable { let source: ShowSource; let title: String; var id: String { source.key } }
    /// Schon begonnene Show: erst fragen, ob weiter oder von vorne.
    var choice: Choice?
    private var hasBegun = false
    /// Auflösung des Fernsehers, sobald einer per AirPlay oder Kabel verbunden ist.
    var tv: CGSize? { didSet { updateCanvas(); if tv == nil { isRemoteHidden = false } } }
    @ObservationIgnored var deviceCanvas = CGSize(width: 1206, height: 2622) { didSet { updateCanvas() } }

    private init() {
        show = ShowEngine(index: index)
        index.settings = { [show] in show.settings }
        index.isShowing = { [show] in show.isActive }
        index.onClusters = { [people] in await people.receive($0) }
        show.namesOn = { [people] in await people.names(on: $0) }
        show.placeNames = { [discover] in discover.places.map { $0.title.components(separatedBy: ",")[0] }.filter { !$0.isEmpty } }
        NowPlaying.shared.connect(show)
        people.onGrowth = { [weak self] in
            guard let self, case .people(let ids, let together)? = self.show.session?.source else { return }
            Task { let s = await self.people.assets(of: ids, together: together); self.show.extend(s.assets, clips: s.clips) }
        }
        BackgroundWork.shared.nightJob = { [weak self] in await self?.begin(); await self?.index.finishOvernight() }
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
        Task { await discover.refresh(index.insights) }
        index.start(needsFaces: await people.load(show.settings.peopleSource, cached: clusters))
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
        Task { await begin(); index.resumeIfNeeded() }
    }

    func enteredBackground() {
        show.captions.cancel()
        Task { await show.sessions.save(); await show.captions.gemma.unload() }
        if index.isWorking { BackgroundWork.shared.scheduleNight() }
    }

    // MARK: Wiedergabe

    var peopleSource: ShowSource { .people(Array(people.selection), together: together && people.selection.count > 1) }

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
        show.start(found.assets, clips: found.clips, session: session, cover: cover)
    }

    /// Alles, was zu einer Quelle gehört, älteste zuerst.
    func assets(of source: ShowSource) async -> PeopleStore.Selection {
        var found = PeopleStore.Selection()
        switch source {
        case .people(let ids, let together): found = await people.assets(of: ids, together: together)
        case .search(let text):
            let r = await find(text)
            found.assets = r.assets; found.clips = r.clips
        case .album(let id): found.assets = await PhotoLibrary.album(id)
        case .picked(let ids): found.assets = await PhotoLibrary.assets(ids: ids)
        default:
            let insights = index.insights
            found.assets = await Task.detached { await PhotoLibrary.everything().filter { Discover.matches($0, source, insights) } }.value
        }
        found.assets.sort { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }
        return found
    }

    func find(_ text: String) async -> SearchService.Result {
        await search.find(text, people: people, places: discover.places.filter { !$0.title.isEmpty }.compactMap { p in if case .place(let id) = p.source { (id, p.title) } else { nil } }, insights: index.insights, clips: index.clips)
    }

    /// Irgendetwas Schönes, ohne lange zu überlegen.
    func surprise() {
        let list = (discover.trips + discover.topics + discover.places + discover.years).filter { !$0.title.isEmpty }
        if let c = list.randomElement() { Task { await play(c.source, title: c.title, fresh: true) } } else { Task { await play(.all, title: "Alle Momente") } }
    }
}
