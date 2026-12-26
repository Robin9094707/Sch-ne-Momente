import Photos
import SwiftUI

@MainActor @Observable final class AppModel {
    static let shared = AppModel()

    enum Tab: Hashable { case today, people, discover, settings }

    let index = IndexCenter()
    let people = PeopleStore()
    let discover = Discover()
    let show: ShowEngine
    var tab = Tab.today
    var access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    var together = UserDefaults.standard.bool(forKey: "together") { didSet { UserDefaults.standard.set(together, forKey: "together") } }
    var isPreparing = false
    struct Choice: Identifiable { let source: ShowSource; let title: String; var id: String { source.key } }
    /// Schon begonnene Show: erst fragen, ob weiter oder von vorne.
    var choice: Choice?
    private var hasBegun = false
    /// Auflösung des Fernsehers, sobald einer per AirPlay oder Kabel verbunden ist.
    var tv: CGSize? { didSet { updateCanvas() } }
    @ObservationIgnored var deviceCanvas = CGSize(width: 1206, height: 2622) { didSet { updateCanvas() } }

    private init() {
        show = ShowEngine(index: index)
        index.settings = { [show] in show.settings }
        index.isShowing = { [show] in show.isActive }
        index.onClusters = { [people] in await people.receive($0) }
        show.namesOn = { [people] in await people.names(on: $0) }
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
    func play(_ source: ShowSource, title: String, fresh: Bool = false) async {
        guard !isPreparing else { return }
        isPreparing = true
        defer { isPreparing = false }
        var found = PeopleStore.Selection()
        switch source {
        case .people(let ids, let together): found = await people.assets(of: ids, together: together)
        case .album(let id): found.assets = await PhotoLibrary.album(id)
        case .picked(let ids): found.assets = await PhotoLibrary.assets(ids: ids)
        default:
            let insights = index.insights
            found.assets = await Task.detached { await PhotoLibrary.everything().filter { Discover.matches($0, source, insights) } }.value
        }
        var session = show.sessions.session(for: source) ?? ShowSession(source: source, title: title)
        if !title.isEmpty { session.title = title }
        if fresh { session.restart() }
        show.start(found.assets, clips: found.clips, session: session)
    }
}
