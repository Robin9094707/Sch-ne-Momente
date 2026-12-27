import Photos
import SwiftUI

/// Die Regie. Stellt Folien auf Vorrat zusammen und sorgt dafür, dass immer pünktlich etwas Neues kommt –
/// auch ohne Internet: Dann entsteht sofort eine neue Collage aus bereits geladenen Bildern.
@MainActor @Observable final class ShowEngine {
    private(set) var current: Slide?
    /// Liegen noch unter der neuen Folie, bis deren Übergang fertig ist. Mehrere, falls schnell weitergewischt wird.
    private(set) var outgoing: [Slide] = []
    private(set) var isActive = false
    private(set) var isPaused = false
    private(set) var problem: String?
    private(set) var session: ShowSession?
    private(set) var isCatchingUp = false
    private(set) var endsAt: Date?
    private(set) var slideStarted = Date.now
    var settings = ShowSettings.load() {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            music.apply(live)
            Look.shared.follow(settings)
            guard isActive else { return }
            if settings.photosPerCollage != oldValue.photosPerCollage || settings.styles != oldValue.styles || settings.effects != oldValue.effects || settings.effectFrequency != oldValue.effectFrequency || settings.atmospheres != oldValue.atmospheres || settings.atmosphere != oldValue.atmosphere { discardStock() }
            if settings.order != oldValue.order || settings.fromYear != oldValue.fromYear || settings.toYear != oldValue.toYear || settings.videos != oldValue.videos { Task { await arrange(); discardStock() } }
        }
    }
    /// Fertiger Abend, der die eigenen Einstellungen nur überlagert.
    var program: Program? {
        didSet {
            act = 0; actStarted = .now
            guard program != oldValue else { return }
            music.apply(live)
            if isActive { Task { await arrange(); discardStock() } }
        }
    }
    /// Was gerade wirklich gilt.
    var live: ShowSettings { program?.applied(to: settings, act: act) ?? settings }
    /// Laufendes Kapitel des großen Abends.
    private(set) var act = 0
    private var actStarted = Date.now
    private static let actLength = 7.0 * 60

    /// Wartet unsichtbar unter der laufenden Folie: Karten, Videos und große Bilder sind dadurch
    /// fertig geladen, bevor sie zu sehen sind.
    private(set) var upcoming: Slide?
    var queue: [Slide] { ready }

    struct Lens: Equatable { var scale: CGFloat = 1; var anchor = UnitPoint.center }
    /// Ausschnitt, den die Fernbedienung auf dem Fernseher vergrößert.
    var lens = Lens() { didSet { guard !isPaused else { return }; if lens.scale > 1.05, oldValue.scale <= 1.05 { heldFor = Date.now.timeIntervalSince(slideStarted) } else if lens.scale <= 1.05, oldValue.scale > 1.05 { slideStarted = Date.now - heldFor } } }
    struct Reaction: Identifiable { let id = UUID(); let symbol: String; let x = Double.random(in: 0.12...0.88); let start = Date.now }
    private(set) var reactions: [Reaction] = []
    private(set) var score = (right: 0, total: 0)

    /// Größe des Ausgabebildschirms in Pixeln (Fernseher oder Gerät).
    @ObservationIgnored var canvas = CGSize(width: 1920, height: 1080)
    /// Ausgeblendete Menschen: Was hier abgelehnt wird, kommt nie auf die Bühne.
    @ObservationIgnored var isAllowed: (PHAsset) -> Bool = { _ in true }
    @ObservationIgnored var knownNames: () -> [String] = { [] }
    @ObservationIgnored var portraitPhotos: () async -> (name: String, assets: [PHAsset])? = { nil }
    @ObservationIgnored var placeNames: () -> [String] = { [] }
    @ObservationIgnored var facts: () -> [Fact] = { [] }
    @ObservationIgnored var namesOn: ([PHAsset]) async -> [String] = { _ in [] }

    let captions = CaptionService()
    let music = MusicPlayer()
    let sessions = SessionStore()
    let index: IndexCenter

    /// Zuletzt gezeigte Bilder, neueste zuerst: zum Zurückgehen und Ausblenden.
    private(set) var lately: [PHAsset] = []
    private var sinceLive = 3
    /// Eine Show nur aus Live-Fotos bewegt jedes Bild.
    private var isLiveShow: Bool { if case .search(let t)? = session?.source { t.range(of: "\\blive(\\b|-?(foto|bild))", options: [.regularExpression, .caseInsensitive]) != nil } else { false } }
    /// Ist das iPhone heiß oder spart es Strom, fällt alles Rechenintensive weg.
    static var isLight: Bool { isStrained || Look.shared.motion == .calm }
    nonisolated static var isStrained: Bool { ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue || ProcessInfo.processInfo.isLowPowerModeEnabled }
    private static let stock = 4
    private var pool: [PHAsset] = []
    private var clipFilter: [String: Set<Int>] = [:]
    private var moments: [[PHAsset]] = []
    private var queued: Set<String> = []
    private var ready: [Slide] = []
    private var history: [Slide] = []
    private var reserve: [SlideItem] = []
    private var generation = 0
    private var shown = 0
    private var heldFor: TimeInterval = 0
    private var tasks: [Task<Void, Never>] = []
    private var lastStyles: [CollageStyle] = []
    private var lastTransitions: [SlideTransition] = []
    private var lastPlace: CLLocation?
    private var lastAtmosphere: Atmosphere?
    private var sinceVideo = 3
    private var recentTitles: [String] = []
    private var resuming: [String] = []
    private var hasPhotos = false
    #if DEBUG
    private var samples: [SlideItem] = []
    #endif
    private var sinceSpecial = 0
    private var lastNumbers = -100
    private var lastDate: Date?

    init(index: IndexCenter) { self.index = index }

    // MARK: Steuerung

    func start(_ assets: [PHAsset], clips: [String: Set<Int>], session new: ShowSession, cover: PHAsset? = nil) {
        // Läuft schon etwas, bleibt es liegen, bis der neue Vorspann es überdeckt.
        let previous = current, wasPlaying = isActive, timer = endsAt
        end(keepsMusic: wasPlaying && !assets.isEmpty)
        guard !assets.isEmpty else { problem = "Hier gibt es noch keine passenden Fotos."; return }
        isActive = true; isPaused = false; problem = nil; sinceVideo = 3; lastPlace = nil; lastDate = nil; hasPhotos = false; sinceSpecial = 0; score = (0, 0); endsAt = timer; current = previous
        pool = assets; clipFilter = clips
        resuming = new.last
        session = new; act = 0; actStarted = .now; lastNumbers = -100
        session?.total = eligible().count
        sessions.update(session!)
        if wasPlaying { music.apply(live) } else { music.start(live) }
        // Der Vorspann braucht nichts zu laden. Dahinter entstehen in Ruhe die ersten Folien.
        let count = session!.total, resumes = !new.seen.isEmpty
        let opening = Slide(content: .title(TitleCard(title: new.title, subtitle: resumes ? "Weiter geht’s bei Bild \((new.seen.count + 1).formatted()) von \(count.formatted())" : count == 1 ? "Ein Bild" : "\(count.formatted()) Bilder und Filme", isOpening: true)), showsInfo: false)
        show(opening)
        if let cover { Task { if let r = await ImageLoader.shared.load(cover, maxPixel: 1400, timeout: 3) { withAnimation(.smooth(duration: 1.2)) { opening.poster = r.image } } } }
        tasks = [Task { await arrange(); await produce() }, Task { await direct() }]
    }

    /// Hält an und merkt sich die Stelle.
    func stop() {
        end()
        Task { await sessions.save() }
    }

    private func end(keepsMusic: Bool = false) {
        tasks.forEach { $0.cancel() }
        tasks = []; ready = []; upcoming = nil; history = []; pool = []; moments = []; queued = []; reserve = []; generation += 1
        isActive = false; endsAt = nil; isCatchingUp = false
        current = nil; outgoing = []; session = nil; lens = Lens(); reactions = []
        captions.cancel()
        if !keepsMusic { music.stop() }
    }

    /// Neue Treffer aus der laufenden Analyse einreihen.
    func extend(_ assets: [PHAsset], clips: [String: Set<Int>]) {
        guard isActive, assets.count > pool.count else { return }
        pool = assets; clipFilter = clips
        Task { await arrange() }
    }

    func next() { advance() }

    func previous() {
        guard history.count > 1 else { return }
        ready.insert(history.removeLast(), at: 0)
        show(history.removeLast())
    }

    /// Springt direkt zu einer Folie aus der Vorschau.
    func jump(to slide: Slide) {
        guard let i = ready.firstIndex(where: { $0.id == slide.id }) else { return }
        ready.remove(at: i); show(slide)
    }

    /// Zeigt ein einzelnes Bild der Collage sofort groß.
    func spotlight(_ item: SlideItem) {
        show(Slide(content: .photos(.hero), items: [item], backdrop: current?.backdrop, tone: current?.tone ?? Tone(), showsInfo: false, mood: current?.mood ?? .calm))
    }

    func react(_ symbol: String) {
        let r = Reaction(symbol: symbol)
        reactions = (reactions + [r]).suffix(24)
        Task { try? await Task.sleep(for: .seconds(4.5)); reactions.removeAll { $0.id == r.id } }
    }

    func answer(_ i: Int) {
        guard let slide = current, case .quiz(let q) = slide.content, !slide.isRevealed else { return }
        slide.picked = i
        score.total += 1
        if i == q.answer { score.right += 1; for _ in 0..<8 { react("🎉") } }
        withAnimation(.bouncy) { slide.isRevealed = true }
        // Noch kurz die Lösung genießen, dann geht es weiter.
        slideStarted = Date.now - max(0, slide.duration(live.duration) - 5)
    }

    func togglePause() {
        isPaused.toggle()
        if isPaused { if lens.scale <= 1.05 { heldFor = Date.now.timeIntervalSince(slideStarted) } } else { slideStarted = Date.now - heldFor }
        music.setPaused(isPaused)
    }

    /// Springt zum nächsten Moment, überspringt also den Rest von diesem.
    func skipMoment() {
        if !moments.isEmpty { moments.removeFirst() }
        discardStock(); advance()
    }

    func hideCurrent() {
        guard let slide = current else { return }
        // Nur, was wirklich zu sehen ist – nicht die still aussortierten Bilder.
        let ids = Set(slide.items.isEmpty ? slide.assetIDs : slide.items.map(\.id))
        guard !ids.isEmpty else { return }
        sessions.block(Array(ids))
        reserve.removeAll { ids.contains($0.id) }
        history.removeAll { $0.id == slide.id }
        advance()
    }

    /// Jemand wurde gerade ausgeblendet: alles Vorbereitete prüfen und nötigenfalls sofort weiterblenden.
    func purge() {
        guard isActive else { return }
        func isBad(_ s: Slide) -> Bool { s.items.contains { !isAllowed($0.asset) } }
        discardStock()
        moments = []
        reserve.removeAll { !isAllowed($0.asset) }
        history.removeAll(where: isBad)
        outgoing.removeAll(where: isBad)
        if eligible().isEmpty { end(); problem = "Mit den ausgeblendeten Personen bleiben hier keine Bilder übrig."; return }
        if let current, isBad(current) {
            let cover = improvise() ?? Slide(content: .title(TitleCard(title: session?.title ?? "Schöne Momente", subtitle: "Gleich geht es weiter", isOpening: true)), showsInfo: false)
            show(cover)
            outgoing = []
        }
        Task { await arrange() }
    }

    func setTimer(minutes: Int?) { endsAt = minutes.map { Date.now.addingTimeInterval(Double($0) * 60) } }
    func dismissProblem() { problem = nil }

    // MARK: Vorrat

    private func discardStock() { ready.removeAll(); upcoming = nil; generation += 1; queued = session?.seen ?? [] }

    private func eligible(_ list: [PHAsset]? = nil) -> [PHAsset] {
        let live = self.live
        return (list ?? pool).filter { a in
            if sessions.blocked.contains(a.localIdentifier) || !isAllowed(a) { return false }
            if live.fromYear > 0 || live.toYear > 0 {
                guard let d = a.creationDate else { return false }
                let y = Calendar.current.component(.year, from: d)
                if live.fromYear > 0, y < live.fromYear { return false }
                if live.toYear > 0, y > live.toYear { return false }
            }
            if a.mediaType == .video { return live.videos != .off && !clips(of: a).isEmpty }
            return !(live.skipDocuments && index.insights[a.localIdentifier]?.isDocument == true)
        }
    }

    private func clips(of video: PHAsset) -> [VideoClip] {
        let all = index.clips[video.localIdentifier] ?? []
        guard let wanted = clipFilter[video.localIdentifier] else { return all }
        return all.enumerated().filter { wanted.contains($0.offset) }.map(\.element)
    }

    private func arrange() async {
        let all = eligible()
        session?.total = all.count
        let seen = session?.seen ?? []
        var open = all.filter { !seen.contains($0.localIdentifier) && !queued.contains($0.localIdentifier) }
        if open.isEmpty, !all.isEmpty {
            // Alles gesehen: neue Runde, neu gemischt.
            session?.restart(); session?.rounds += 1
            queued = []; open = all
        }
        let list = await Moments.arrange(open, order: live.order)
        guard isActive else { return }
        moments = list
        if !resuming.isEmpty {
            // Mit der Folie weitermachen, bei der zuletzt Schluss war.
            let ids = Set(resuming), again = pool.filter { ids.contains($0.localIdentifier) }
            resuming = []
            if !again.isEmpty { moments.insert(again, at: 0) }
        }
    }

    private func produce() async {
        var failures = 0
        while !Task.isCancelled {
            guard ready.count < Self.stock else { try? await Task.sleep(for: .milliseconds(200)); continue }
            let g = generation
            let made = await composeInTime()
            guard !Task.isCancelled else { return }
            if made.isEmpty {
                failures += 1
                if failures == 8, !hasPhotos, reserve.isEmpty { problem = "Die Fotos lassen sich gerade nicht aus iCloud laden. Prüfe bitte die Internetverbindung." }
                try? await Task.sleep(for: .milliseconds(failures > 4 ? 3000 : 50))
                continue
            }
            failures = 0
            guard g == generation else { continue }
            ready += made
            made.forEach(describe)
        }
    }

    /// Hängt irgendetwas (iCloud, Karten, Vision), wird diese Folie aufgegeben und sofort die nächste begonnen.
    private func composeInTime() async -> [Slide] {
        let isFirst = !hasPhotos && ready.isEmpty
        return await withCheckedContinuation { c in
            let once = Once(c)
            let work = Task { once.resume(await compose(isFirst: isFirst)) }
            Task { try? await Task.sleep(for: .seconds(isFirst ? 8 : 35)); if once.isOpen { work.cancel(); once.resume([]) } }
        }
    }

    /// Gibt bei Speichermangel die Reserve frei, behält aber genug zum Weiterspielen.
    func trimMemory() { reserve = reserve.suffix(3); if ready.count > 1 { ready.removeLast(ready.count - 1) }; if upcoming?.id != ready.first?.id { upcoming = nil } }

    private func direct() async {
        while !Task.isCancelled {
            if let end = endsAt {
                if Date.now >= end { stop(); return }
                if end.timeIntervalSinceNow < 20 { music.fadeAway(end.timeIntervalSinceNow) }
            }
            if program == .grand, !isPaused, Date.now.timeIntervalSince(actStarted) > Self.actLength { nextAct() }
            if let slide = current {
                let left = slide.duration(live.duration) - Date.now.timeIntervalSince(slideStarted)
                if case .quiz = slide.content, !slide.isRevealed, left < 5 { withAnimation(.bouncy) { slide.isRevealed = true } }
                if !isPaused, lens.scale <= 1.05, left <= 0 {
                    // Der Wechsel fällt auf den Taktanfang, wartet dafür aber höchstens gut vier Sekunden.
                    if live.onBeat, left > -4.4, let wait = music.untilBar, wait > 0.12, wait < 4.4 { try? await Task.sleep(for: .milliseconds(Int(min(100, wait * 1000 - 60)))); continue }
                    advance()
                }
                // Die nächste Folie rechtzeitig unter der laufenden aufbauen.
                else if upcoming == nil, outgoing.isEmpty, let next = ready.first, left < next.lead { prepare(next); upcoming = next }
            } else if !ready.isEmpty { show(ready.removeFirst()) }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// Das nächste Kapitel beginnt mit einem eigenen Titel. Was schon fertig ist, wird vorher noch gezeigt.
    private func nextAct() {
        act += 1; actStarted = .now
        let title = Slide(content: .title(TitleCard(title: Program.acts[act % Program.acts.count].title, subtitle: "Kapitel \(act % Program.acts.count + 1)")), showsInfo: false, mood: .festive)
        title.poster = reserve.last?.image
        ready = Array(ready.prefix(1)) + [title]
        generation += 1; queued = session?.seen ?? []
        if let first = ready.first { queued.formUnion(first.assetIDs) }
        music.apply(live)
    }

    /// Geht immer sofort weiter: mit einer fertigen Folie, sonst mit einer neuen Collage aus dem Vorrat.
    private func advance() {
        if !ready.isEmpty { isCatchingUp = false; show(ready.removeFirst()) } else if let spare = improvise() { isCatchingUp = true; show(spare) }
    }

    private func improvise() -> Slide? {
        guard !reserve.isEmpty else { return nil }
        let count = min(reserve.count, live.photosPerCollage > 0 ? live.photosPerCollage : [1, 2, 3, 4].randomElement()!)
        let items = Array(reserve.shuffled().prefix(count))
        let source = history.last { s in s.items.contains { $0.id == items[0].id } }
        return Slide(content: .photos(pickStyle(items)), items: items, backdrop: source?.backdrop ?? current?.backdrop, tone: source?.tone ?? Tone(), showsInfo: false, assetIDs: [], mood: current?.mood ?? .calm)
    }

    private func prepare(_ slide: Slide) {
        guard !slide.isPrepared else { return }
        slide.isPrepared = true
        let wanted = live.moodDirects ? SlideTransition.matching(slide.mood) : Array(live.transitions)
        let light = live.transitions.intersection([.fade, .slide, .zoom, .rise, .drop])
        slide.transition = Director.pick(Self.isLight && !light.isEmpty ? light : live.transitions, preferring: wanted, avoiding: lastTransitions) ?? .fade
        lastTransitions = (lastTransitions + [slide.transition]).suffix(2)
    }

    private func show(_ slide: Slide) {
        problem = nil; upcoming = nil; lens = Lens()
        slideStarted = .now; heldFor = 0; shown += 1
        slide.order = shown
        prepare(slide)
        if !slide.items.isEmpty { hasPhotos = true; let ids = Set(slide.items.map(\.id)); lately = Array((slide.items.map(\.asset) + lately.filter { !ids.contains($0.localIdentifier) }).prefix(60)) }
        if case .title(let t) = slide.content, t.isOpening {} else { history.append(slide) }
        if history.count > 5 { history.removeFirst() }
        // Zugeschnittene Porträts taugen nicht als Vorrat für Collagen.
        if case .years = slide.content {} else if case .quiz = slide.content {} else { reserve = (reserve + slide.items.filter { i in !reserve.contains { $0.id == i.id } }).suffix(8) }
        outgoing = (outgoing + [current].compactMap { $0 }).filter { $0.id != slide.id }.suffix(3)
        current = slide
        Task { try? await Task.sleep(for: .seconds(slide.transition.duration + 0.8)); if current?.id == slide.id { outgoing = [] } }
        music.follow(slide.mood)
        if case .clip(let c) = slide.content, !c.loops { music.duck(live.clipSound) } else { music.duck(false) }
        NowPlaying.shared.update(title: slide.label.text, show: session?.title ?? "", image: slide.items.first?.image)
        if !slide.assetIDs.isEmpty, session != nil { session!.markSeen(slide.assetIDs, showing: slide.items.isEmpty ? nil : slide.items.map(\.id)); sessions.update(session!) }
    }

    // MARK: Zusammenstellen

    private func pickStyle(_ items: [SlideItem]) -> CollageStyle {
        let allowed = CollageStyle.allCases.filter { live.styles.contains($0) }
        if items.count == 1 {
            let single = allowed.filter { [.hero, .prints, .editorial, .postcard, .cinema].contains($0) }
            return allowed.contains(.hero) && Double.random(in: 0..<1) < 0.4 ? .hero : single.randomElement() ?? .hero
        }
        var options = allowed.filter { $0 != .hero && $0 != .cinema }
        if items.count > 2 { options.removeAll { $0 == .postcard } }
        if items.count < 3 { options.removeAll { $0 == .film || $0 == .carousel || $0 == .gallery && items.count < 2 } }
        if items.count > 6 { options.removeAll { $0 == .gallery || $0 == .prints || $0 == .slices || $0 == .fan } }
        if items.count < 4 { options.removeAll { $0 == .ring } }
        if items.count < 3 { options.removeAll { $0 == .fan } }
        if items.count > 6 { options.removeAll { [.line, .book, .float, .spotlight].contains($0) } }
        if items.count > 9 { options.removeAll { $0 == .ring } }
        let fresh = options.filter { !lastStyles.contains($0) }
        let style = (fresh.isEmpty ? options : fresh).randomElement() ?? .mosaic
        lastStyles = (lastStyles + [style]).suffix(min(2, max(0, options.count - 1)))
        return style
    }

    /// Nächste Fotos – oder ein Video, wenn gerade eines passt.
    private func takeCandidates(_ wanted: Int) async -> [PHAsset] {
        if moments.isEmpty { await arrange() }
        var out: [PHAsset] = []
        let mixes = live.photosPerCollage > 0 || live.order == .random
        while out.count < wanted, !moments.isEmpty {
            guard let first = moments[0].first else { moments.removeFirst(); continue }
            if first.mediaType == .video {
                if !out.isEmpty { break }
                moments[0].removeFirst()
                if sinceVideo < live.videos.spacing {
                    // Noch zu früh für das nächste Video: später zeigen.
                    if moments.contains(where: { $0.contains { $0.mediaType == .image } }) { moments.append([first]); continue }
                }
                queued.insert(first.localIdentifier)
                return [first]
            }
            let run = moments[0].prefix { $0.mediaType == .image }.prefix(wanted - out.count)
            out += run
            moments[0].removeFirst(run.count)
            if moments[0].isEmpty { moments.removeFirst(); if !mixes { break } }
        }
        out.forEach { queued.insert($0.localIdentifier) }
        return out
    }

    private func compose(isFirst: Bool) async -> [Slide] {
        var count = live.photosPerCollage > 0 ? live.photosPerCollage : isFirst ? 3 : [1, 1, 2, 3, 3, 4, 4, 5, 5, 6].randomElement()!
        let extra = live.smartSelection && !isFirst ? max(1, count / 2) : 0
        let candidates = await takeCandidates(count + extra)
        guard let first = candidates.first else { return [] }
        if first.mediaType == .video { return await composeClip(first).map { [$0] } ?? [] }
        sinceVideo += 1

        // 1. Kleine Vorschauen beurteilen – meist schon bekannt oder auf dem Gerät.
        // Bei knappem Vorrat wird nicht lange auf iCloud gewartet.
        let hurry = ready.count < 2, known = index.insights, limit = isFirst ? 2.5 : hurry ? 4 : 8
        let judged = await withTaskGroup(of: (Int, Insight?, UIImage?).self) { group in
            for (i, a) in candidates.enumerated() {
                group.addTask {
                    guard let r = await ImageLoader.shared.load(a, maxPixel: 640, timeout: limit) else { return (i, nil, nil) }
                    if let hit = known[a.localIdentifier] { return (i, hit, r.image) }
                    return (i, await PhotoAnalyzer.analyze(r.image, id: a.localIdentifier, on: .show) ?? Insight(id: a.localIdentifier), r.image)
                }
            }
            return await group.reduce(into: [Int: (Insight, UIImage)]()) { if let a = $1.1, let p = $1.2 { $0[$1.0] = (a, p) } }
        }
        func rank(_ i: Int) -> Float {
            guard let a = judged[i]?.0 else { return -9 }
            return (live.smartSelection ? a.score : 0) + (candidates[i].isFavorite ? 0.6 : 0) - (a.isDocument ? 1.5 : 0)
        }
        var chosen = judged.keys.sorted { (rank($0), -$0) > (rank($1), -$1) }
        if live.skipDocuments { let good = chosen.filter { judged[$0]?.0.isDocument != true }; if !good.isEmpty { chosen = good } }
        count = min(count, chosen.count)
        guard count > 0 else { return [] }
        // Live-Fotos bekommen immer wieder ihren eigenen Auftritt, die übrigen Bilder kommen gleich danach.
        sinceLive += 1
        if live.livePhotos, !isFirst, live.photosPerCollage <= 1 || isLiveShow, isLiveShow || (live.liveAmount != .off && sinceLive >= live.liveAmount.spacing), let i = chosen.first(where: { candidates[$0].mediaSubtypes.contains(.photoLive) }) {
            let later = candidates.enumerated().filter { $0.offset != i }.map(\.element)
            if !later.isEmpty { later.forEach { queued.remove($0.localIdentifier) }; moments.insert(later, at: 0) }
            chosen = [i]; count = 1; sinceLive = 0
        }
        // Was aussortiert wurde, gilt als erledigt und kommt erst in der nächsten Runde wieder.
        let dropped = chosen.dropFirst(count).map { candidates[$0].localIdentifier }
        chosen = Array(chosen.prefix(count)).sorted()

        // 2. Gewinner in Bildschirmauflösung laden.
        let edge = max(canvas.width, canvas.height)
        let pixel = min(3840, edge * [1: 1.1, 2: 0.8, 3: 0.7, 4: 0.6][count, default: 0.5])
        let loaded = await withTaskGroup(of: (Int, ImageLoader.Result?).self) { group in
            for i in chosen { group.addTask { (i, await ImageLoader.shared.load(candidates[i], maxPixel: pixel, timeout: isFirst ? 2.5 : hurry ? 5 : 12)) } }
            return await group.reduce(into: [Int: ImageLoader.Result]()) { $0[$1.0] = $1.1 }
        }
        let sharp = chosen.filter { loaded[$0]?.isFull == true }
        if !sharp.isEmpty { chosen = sharp }
        guard let best = chosen.max(by: { rank($0) < rank($1) }), let lead = judged[best] else { return [] }

        let assets = chosen.map { candidates[$0] }, date = assets[0].creationDate
        let tags = Array(Set(chosen.flatMap { judged[$0]?.0.tags ?? [] }))
        let mood = Mood.guess(tags: tags, tone: lead.0.tone, date: date)

        // 3. Hin und wieder ein lokaler Fotoeffekt, immer einheitlich für die ganze Folie.
        let effect = !isFirst && Double.random(in: 0..<1) < live.effectFrequency.chance ? Director.pick(live.effects, preferring: PhotoEffect.matching(mood), avoiding: []) : nil
        var items: [SlideItem] = []
        for i in chosen {
            guard var image = loaded[i]?.image else { continue }
            var boxes = judged[i]?.0.boxes
            if boxes == nil, let preview = judged[i]?.1 { boxes = await PhotoAnalyzer.faces(preview) }
            if let effect { image = await PhotoAnalyzer.apply(effect, to: image) }
            items.append(SlideItem(asset: candidates[i], image: image, focus: judged[i]?.0.focus, faces: boxes ?? []))
        }
        guard !items.isEmpty else { return [] }
        let style = sinceLive == 0 && items.count == 1 ? .hero : pickStyle(items)
        async let backdrop = PhotoAnalyzer.backdrop(lead.1)
        let cutout = style == .hero && live.depth && !isFirst && !Self.isLight ? await PhotoAnalyzer.cutout(items[0].image) : nil
        let info = await makeInfo(assets, isFirst: isFirst)
        let showsInfo = switch live.info { case .always: true; case .off: false; case .sometimes: Int.random(in: 0..<3) == 0 }
        let atmosphere = !Self.isLight && Double.random(in: 0..<1) < live.atmosphere.chance ? Director.pick(live.atmospheres, preferring: Atmosphere.matching(mood, tags: tags), avoiding: [lastAtmosphere].compactMap { $0 }) : nil
        if atmosphere != nil { lastAtmosphere = atmosphere }
        let slide = Slide(content: .photos(style), items: items, backdrop: await backdrop, tone: lead.0.tone, showsInfo: showsInfo, cutout: cutout,
                          assetIDs: items.map(\.id) + dropped, date: date, info: info, mood: mood, atmosphere: atmosphere)
        slide.tags = tags
        var out: [Slide] = []
        if !isFirst { out = await flight(to: assets, info: info); if out.isEmpty, let c = chapter(date, info: info, poster: items[0].image) { out = [c] } }
        lastDate = date
        out.append(await alive(slide) ?? slide)
        sinceSpecial += 1
        if !isFirst, live.specialFrequency != .off, sinceSpecial >= (program == .quiz ? 1 : live.specialFrequency.spacing), let s = await composeSpecial() { out.append(s); sinceSpecial = 0 }
        return out
    }

    /// Zwischentitel, wenn die Reise durch die Zeit einen Sprung macht.
    private func chapter(_ date: Date?, info: SlideInfo, poster: UIImage) -> Slide? {
        guard live.titles, live.order != .random, let date, let lastDate, abs(date.timeIntervalSince(lastDate)) > 40 * 86400 else { return nil }
        let de = Locale(identifier: "de_DE"), newYear = !Calendar.current.isDate(date, equalTo: lastDate, toGranularity: .year)
        guard live.order == .oldest || live.order == .newest ? newYear : Double.random(in: 0..<1) < 0.2 else { return nil }
        let month = date.formatted(.dateTime.month(.wide).year().locale(de)), place = info.coordinate == nil ? nil : info.title.components(separatedBy: ",")[0]
        let slide = Slide(content: .title(TitleCard(title: live.order == .oldest || live.order == .newest ? date.formatted(.dateTime.year()) : place ?? month, subtitle: place == nil ? "" : month)), showsInfo: false, date: date, mood: .nostalgic)
        slide.poster = poster
        return slide
    }

    /// Ein einzelnes Live-Foto bewegt sich.
    private func alive(_ slide: Slide) async -> Slide? {
        guard live.livePhotos, slide.style == .hero, slide.items.count == 1, slide.items[0].asset.mediaSubtypes.contains(.photoLive),
              let video = await ImageLoader.shared.livePhoto(slide.items[0].asset), let length = try? await video.load(.duration), length.seconds > 0.8 else { return nil }
        let clip = ClipPlayback(asset: video, range: CMTimeRange(start: .zero, duration: length), aspect: slide.items[0].aspect, loops: true)
        let out = Slide(content: .clip(clip), items: slide.items, backdrop: slide.backdrop, tone: slide.tone, showsInfo: slide.showsInfo, assetIDs: slide.assetIDs, date: slide.date, info: slide.info, mood: slide.mood, atmosphere: slide.atmosphere)
        out.tags = slide.tags
        return out
    }

    private func composeSpecial() async -> Slide? {
        switch live.specials.randomElement() {
        case .compare: await composeCompare()
        case .quiz: await composeQuiz()
        case .years: await composeYears()
        case .puzzle: await composePuzzle()
        case .numbers: await composeNumbers()
        case nil: nil
        }
    }

    /// Ein Bild, das sich erst nach und nach zeigt.
    private func composePuzzle() async -> Slide? {
        let photos = some { $0.mediaType == .image }, nice = photos.filter { (index.insights[$0.localIdentifier]?.score ?? 0) > 0.2 }
        guard let asset = (nice.isEmpty ? photos : nice).randomElement(), let r = await ImageLoader.shared.load(asset, maxPixel: max(canvas.width, canvas.height) * 0.9, timeout: 8) else { return nil }
        let insight = index.insights[asset.localIdentifier]
        return Slide(content: .puzzle((insight?.faces ?? 0) > 0 ? "Wer versteckt sich hier?" : "Erkennt ihr den Moment?"), items: [SlideItem(asset: asset, image: r.image, focus: insight?.focus, faces: insight?.boxes ?? [])],
                     backdrop: await PhotoAnalyzer.backdrop(r.image), tone: insight?.tone ?? Tone(), showsInfo: false, date: asset.creationDate, info: await makeInfo([asset], isFirst: false), mood: .joyful)
    }

    /// Höchstens alle hundert Folien, sonst wird es langweilig.
    private func composeNumbers() async -> Slide? {
        let list = facts()
        guard shown - lastNumbers >= 100, list.count >= 3 else { return nil }
        lastNumbers = shown
        return Slide(content: .numbers(list), backdrop: current?.backdrop, tone: current?.tone ?? Tone(), showsInfo: false, mood: .nostalgic)
    }

    /// Eine zufällige Handvoll statt der ganzen Mediathek: bei vielen zehntausend Bildern würde die Bühne sonst kurz stocken.
    private func some(_ fits: (PHAsset) -> Bool) -> [PHAsset] {
        guard pool.count > 2500 else { return eligible().filter(fits) }
        return eligible((0..<2500).map { _ in pool[Int.random(in: pool.indices)] }).filter(fits)
    }

    /// Ein Gesicht in mehreren Jahren nebeneinander.
    private func composeYears() async -> Slide? {
        guard let found = await portraitPhotos() else { return nil }
        let by = Dictionary(grouping: found.assets) { Calendar.current.component(.year, from: $0.creationDate!) }, years = by.keys.sorted()
        guard years.count >= 3 else { return nil }
        let count = min(5, years.count), picked = (0..<count).map { years[$0 * (years.count - 1) / (count - 1)] }
        var items: [SlideItem] = [], labels: [String] = []
        for y in picked {
            for a in by[y]!.sorted(by: { (index.insights[$0.localIdentifier]?.score ?? 0) > (index.insights[$1.localIdentifier]?.score ?? 0) }).prefix(2) {
                if let face = await face(a) { items.append(SlideItem(asset: a, image: face, focus: nil)); labels.append(String(y)); break }
            }
        }
        guard items.count >= 3 else { return nil }
        let title = found.name.isEmpty ? "Durch die Jahre" : found.name
        let slide = Slide(content: .years(title, labels), items: items, backdrop: await PhotoAnalyzer.backdrop(items.last!.image), showsInfo: false, mood: .nostalgic)
        slide.info.title = title; slide.info.subtitle = "Durch die Jahre"
        return slide
    }

    /// Quadratischer Ausschnitt um das einzige Gesicht, `nil` wenn keines gefunden wird.
    private func face(_ a: PHAsset) async -> UIImage? {
        guard let r = await ImageLoader.shared.load(a, maxPixel: 1800, timeout: 8), let p = await PhotoAnalyzer.portrait(r.image, hint: .zero), abs(p.size.width - p.size.height) < 2, p.size.width >= 160 else { return nil }
        return p
    }

    private func composeWho() async -> Slide? {
        guard let found = await portraitPhotos(), !found.name.isEmpty, let a = found.assets.randomElement(), let face = await face(a) else { return nil }
        var random = SystemRandomNumberGenerator()
        guard let quiz = Quiz.place(found.name, others: knownNames(), question: "Wer ist das?", using: &random) else { return nil }
        let slide = Slide(content: .quiz(quiz), items: [SlideItem(asset: a, image: face, focus: nil)], backdrop: await PhotoAnalyzer.backdrop(face), showsInfo: false, date: a.creationDate, mood: .joyful)
        slide.info.title = quiz.question
        return slide
    }

    private func composeQuiz() async -> Slide? {
        if Int.random(in: 0..<3) == 0, let who = await composeWho() { return who }
        let photos = some { $0.mediaType == .image && $0.creationDate != nil }
        let nice = photos.filter { (index.insights[$0.localIdentifier]?.score ?? 0) > 0.2 }
        guard let asset = (nice.isEmpty ? photos : nice).randomElement(), let date = asset.creationDate, let r = await ImageLoader.shared.load(asset, maxPixel: max(canvas.width, canvas.height) * 0.9, timeout: 8) else { return nil }
        var random = SystemRandomNumberGenerator(), quiz = Quiz.year(Calendar.current.component(.year, from: date), now: Calendar.current.component(.year, from: .now), using: &random)
        if Bool.random(), let l = asset.location, let name = Places.shared.known(l.coordinate), let q = Quiz.place(name.components(separatedBy: ",")[0], others: placeNames(), using: &random) { quiz = q } else if Int.random(in: 0..<3) == 0 { quiz = Quiz.month(Calendar.current.component(.month, from: date), using: &random) }
        let slide = Slide(content: .quiz(quiz), items: [SlideItem(asset: asset, image: r.image, focus: index.insights[asset.localIdentifier]?.focus, faces: index.insights[asset.localIdentifier]?.boxes ?? [])], backdrop: await PhotoAnalyzer.backdrop(r.image), showsInfo: false, date: date, mood: .joyful)
        slide.info.title = quiz.question
        return slide
    }

    /// Dieselben Menschen oder derselbe Ort, Jahre später.
    private func composeCompare() async -> Slide? {
        let photos = some { $0.mediaType == .image && $0.creationDate != nil }.shuffled()
        let year = { (a: PHAsset) in Calendar.current.component(.year, from: a.creationDate!) }
        var pair: (PHAsset, PHAsset)?
        if case .people(let ids, _, _)? = session?.source, ids.count == 1 {
            let faces = photos.filter { (1...3).contains(index.insights[$0.localIdentifier]?.faces ?? 0) }
            if let old = faces.min(by: { year($0) < year($1) }), let late = faces.first(where: { year($0) - year(old) >= 3 }), let early = faces.first(where: { year(late) - year($0) >= 3 }) { pair = (early, late) }
        } else {
            for a in photos.prefix(60) {
                guard let l = a.location else { continue }
                if let b = photos.first(where: { abs(year($0) - year(a)) >= 2 && ($0.location.map { $0.distance(from: l) < 3000 } ?? false) }) { pair = year(a) < year(b) ? (a, b) : (b, a); break }
            }
        }
        guard let (a, b) = pair else { return nil }
        let edge = max(canvas.width, canvas.height) * 0.7
        async let x = ImageLoader.shared.load(a, maxPixel: edge, timeout: 8)
        async let y = ImageLoader.shared.load(b, maxPixel: edge, timeout: 8)
        guard let left = await x, let right = await y else { return nil }
        let items = [(a, left), (b, right)].map { SlideItem(asset: $0.0, image: $0.1.image, focus: index.insights[$0.0.localIdentifier]?.focus, faces: index.insights[$0.0.localIdentifier]?.boxes ?? []) }
        let slide = Slide(content: .compare(String(year(a)), String(year(b))), items: items, backdrop: await PhotoAnalyzer.backdrop(left.image), showsInfo: false, date: a.creationDate, mood: .nostalgic)
        slide.info.title = "Damals und heute"
        if let l = b.location, let name = Places.shared.known(l.coordinate) { slide.info.subtitle = name }
        return slide
    }

    /// Kartenflug, wenn die Reise an einen neuen Ort führt.
    private func flight(to assets: [PHAsset], info: SlideInfo) async -> [Slide] {
        guard let location = assets.compactMap(\.location).first else { return [] }
        let isNew = lastPlace.map { $0.distance(from: location) > 25_000 } ?? true
        guard isNew, live.showPlaces, let name = Places.shared.known(location.coordinate) else { return [] }
        lastPlace = location
        // Lädt schon die kleine Karte nicht, fehlt das Netz – dann lieber kein Flug.
        guard Double.random(in: 0..<1) < live.mapFlights.chance, let poster = await Places.shared.map(location.coordinate) else { return [] }
        let card = PlaceCard(coordinate: location.coordinate, name: name, date: Self.describe(assets.compactMap(\.creationDate).sorted()), seed: .random(in: 0...UInt64.max))
        let slide = Slide(content: .place(card), date: assets[0].creationDate, info: info, mood: .adventure)
        slide.miniMap = poster
        return [slide]
    }

    private func composeClip(_ video: PHAsset) async -> Slide? {
        guard let clip = clips(of: video).max(by: { ($0.faces, $0.length) < ($1.faces, $1.length) }),
              let asset = await ImageLoader.shared.video(video, timeout: 25),
              let track = try? await asset.loadTracks(withMediaType: .video).first, let size = try? await track.load(.naturalSize), let turn = try? await track.load(.preferredTransform) else { return nil }
        sinceVideo = 0
        let real = CGRect(origin: .zero, size: size).applying(turn)
        let still = await ImageLoader.shared.load(video, maxPixel: 1400, timeout: 4)?.image
        let range = CMTimeRange(start: CMTime(seconds: clip.start, preferredTimescale: 600), duration: CMTime(seconds: min(clip.length, live.clipLength), preferredTimescale: 600))
        var backdrop: UIImage?
        var boxes: [CGRect] = []
        if let still { backdrop = await PhotoAnalyzer.backdrop(still); boxes = await PhotoAnalyzer.faces(still) }
        return Slide(content: .clip(ClipPlayback(asset: asset, range: range, aspect: abs(real.width) / max(1, abs(real.height)))), items: still.map { [SlideItem(asset: video, image: $0, focus: nil, faces: boxes)] } ?? [], backdrop: backdrop, showsInfo: live.info != .off,
                     assetIDs: [video.localIdentifier], date: video.creationDate, info: await makeInfo([video], isFirst: false), mood: Mood.guess(tags: [], tone: Tone(), date: video.creationDate))
    }

    // MARK: Bildinfos

    private func makeInfo(_ assets: [PHAsset], isFirst: Bool) async -> SlideInfo {
        var info = SlideInfo()
        let dates = assets.compactMap(\.creationDate).sorted()
        let when = Self.describe(dates)
        var place: String?
        if live.showPlaces {
            // Kommen die Bilder von verschiedenen Orten, werden bis zu drei genannt.
            var spots: [CLLocation] = []
            for l in assets.compactMap(\.location) where !spots.contains(where: { $0.distance(from: l) < 30_000 }) { spots.append(l) }
            var names: [String] = []
            for s in spots.prefix(3) { if let n = await Places.shared.name(s, wait: isFirst ? 0.6 : 2.5), !names.contains(n) { names.append(n) } }
            if spots.count == 1 { place = names.first; info.coordinate = spots[0].coordinate } else if !names.isEmpty {
                place = names.map { $0.components(separatedBy: ",")[0] }.joined(separator: " · ")
            }
        }
        info.title = place ?? when
        let isSameTime = dates.first.map { a in dates.last.map { Calendar.current.isDate(a, equalTo: $0, toGranularity: .year) } ?? true } ?? false
        info.subtitle = [place == nil ? nil : when, isSameTime ? dates.first.flatMap { Self.ago($0) } : nil].compactMap { $0 }.joined(separator: "  ·  ")
        if live.showCamera, assets.count <= 2, assets[0].mediaType == .image, !isFirst { info.camera = await ImageLoader.shared.camera(of: assets[0]) }
        return info
    }

    static func describe(_ dates: [Date]) -> String {
        guard let a = dates.first, let b = dates.last else { return "" }
        let de = Locale(identifier: "de_DE"), calendar = Calendar.current
        if calendar.isDate(a, inSameDayAs: b) { return a.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(de)) }
        if calendar.isDate(a, equalTo: b, toGranularity: .month) { return a.formatted(.dateTime.month(.wide).year().locale(de)) }
        let x = calendar.component(.year, from: a), y = calendar.component(.year, from: b)
        return x == y ? "\(x)" : "\(x) – \(y)"
    }

    static func ago(_ date: Date, now: Date = .now) -> String? {
        let c = Calendar.current
        let years = c.component(.year, from: now) - c.component(.year, from: date)
        if c.component(.day, from: date) == c.component(.day, from: now), c.component(.month, from: date) == c.component(.month, from: now), years > 0 {
            return years == 1 ? "Heute vor einem Jahr" : "Heute vor \(years) Jahren"
        }
        let full = c.dateComponents([.year], from: date, to: now).year ?? 0
        return full < 1 ? nil : full == 1 ? "vor einem Jahr" : "vor \(full) Jahren"
    }

    /// Ergänzt Karte und KI-Text im Hintergrund. Die Folie wartet darauf nie.
    private func describe(_ slide: Slide) {
        if live.miniMap, let c = slide.info.coordinate, slide.showsInfo {
            Task { if let map = await Places.shared.map(c) { withAnimation(.smooth(duration: 0.8)) { slide.miniMap = map } } }
        }
        guard live.ai != .off, slide.showsInfo, !slide.items.isEmpty else { return }
        let settings = live, assets = slide.items.map(\.asset)
        Task {
            var facts = CaptionPrompt.Facts()
            facts.place = slide.info.coordinate == nil ? nil : slide.info.title
            facts.date = Self.describe(assets.compactMap(\.creationDate).sorted())
            if let d = slide.date { facts.daytime = ["nachts", "morgens", "mittags", "nachmittags", "abends"][[0, 0, 1, 1, 2, 3, 3, 4][Calendar.current.component(.hour, from: d) / 3]] }
            facts.names = await namesOn(assets)
            facts.faces = assets.compactMap { index.insights[$0.localIdentifier]?.faces }.max() ?? (slide.items.contains { $0.focus != nil } ? 1 : 0)
            facts.tags = Array(Set(assets.flatMap { index.insights[$0.localIdentifier]?.tags ?? [] } + slide.tags)).sorted()
            facts.photos = assets.count
            guard let answer = await captions.caption(images: slide.items.map(\.image), facts: facts, settings: settings), !recentTitles.contains(answer.caption.title) else { return }
            recentTitles = (recentTitles + [answer.caption.title]).suffix(8)
            if live.moodDirects, let mood = answer.mood { slide.mood = mood }
            withAnimation(.smooth(duration: 1)) { slide.caption = answer.caption }
        }
    }
}

#if DEBUG
extension ShowEngine {
    private func all(_ assets: [PHAsset]) -> [(String, Slide)] {
        let items = samples
        guard items.count > 1 else { return [] }
        let title = Slide(content: .title(TitleCard(title: "Barcelona", subtitle: "Juni 2021", isOpening: true)), showsInfo: false); title.poster = items[0].image
        let quiz = Slide(content: .quiz(Quiz(question: "Wo war das?", options: ["Hamburg", "Barcelona", "München"], answer: 1)), items: [items[0]], showsInfo: false); quiz.isRevealed = true; quiz.picked = 1
        let compare = Slide(content: .compare("2012", "2020"), items: Array(items.prefix(2)), showsInfo: false); compare.info.title = "Damals und heute"; compare.info.subtitle = "Barcelona, Spanien"
        let years = Slide(content: .years("Beispiel", ["2009", "2014", "2018", "2021"]), items: Array(items.prefix(4)), showsInfo: false)
        let puzzle = Slide(content: .puzzle("Erkennt ihr den Moment?"), items: [items[1]], showsInfo: false); puzzle.info.title = "Barcelona, Spanien"; puzzle.info.subtitle = "Juni 2021"
        let numbers = Slide(content: .numbers([Fact(value: 12_480, label: "Bilder"), Fact(value: 37, label: "Orte"), Fact(value: 2009, label: "seit")]), showsInfo: false)
        return [("raetsel", puzzle), ("zahlen", numbers), ("titel", title), ("quiz", quiz), ("vergleich", compare), ("jahre", years)]
    }

    /// Zeigt gezielt einen Kartenflug oder einen Videoausschnitt.
    func present(_ kind: String) async {
        let all = await PhotoLibrary.everything()
        isActive = true; pool = all
        // Wie im echten Ablauf: Vorspann, darunter entsteht die nächste Folie.
        func queue(_ s: Slide) { show(Slide(content: .title(TitleCard(title: "Vorspann", subtitle: "", isOpening: true)), showsInfo: false)); ready = [s]; tasks = [Task { await direct() }] }
        if kind == "place" {
            let c = CLLocationCoordinate2D(latitude: 41.387, longitude: 2.17)
            queue(Slide(content: .place(PlaceCard(coordinate: c, name: "Barcelona, Spanien", date: "Juni 2021", seed: 1))))
        } else if let v = all.first(where: { $0.mediaType == .video }), let slide = await composeClip(v) { queue(slide) } else { problem = "Kein Videoausschnitt" }
    }

    /// Rendert jeden Stil in Fernsehauflösung – zur Sichtprüfung im CI.
    func renderSamples(_ assets: [PHAsset], to folder: URL) async {
        pool = assets; isActive = true
        settings.order = .random; settings.specialFrequency = .off
        var log: [String] = []
        for style in CollageStyle.allCases {
            settings.styles = [style]
            settings.photosPerCollage = [.hero, .cinema, .postcard].contains(style) ? 1 : 4
            queued = []
            await arrange()
            guard let slide = await compose(isFirst: false).last else { log.append("\(style.rawValue): leer"); continue }
            samples = Array((samples + slide.items).suffix(6))
            log.append("\(style.rawValue): \(slide.items.count) Bilder, \(slide.mood.title), \(slide.info.title)")
            if let c = slide.info.coordinate { slide.miniMap = await Places.shared.map(c) }
            if style == .prints { slide.caption = Caption(title: "Ihr und das weite Land", text: "Wind im Haar und keine Eile, irgendwo anzukommen.") }
            let renderer = ImageRenderer(content: SlideView(slide: slide, size: CGSize(width: 1920, height: 1080), settings: settings, isStill: true).environment(\.locale, Locale(identifier: "de_DE")))
            try? renderer.uiImage?.pngData()?.write(to: folder.appending(path: "tv-\(style.rawValue).png"))
        }
        let sample = all(assets)
        for (name, slide) in sample {
            let renderer = ImageRenderer(content: SlideView(slide: slide, size: CGSize(width: 1920, height: 1080), settings: settings, isStill: true).environment(\.locale, Locale(identifier: "de_DE")))
            try? renderer.uiImage?.pngData()?.write(to: folder.appending(path: "tv-\(name).png"))
        }
        let sampleFrame = ImageRenderer(content: ZStack { SlideView(slide: sample[0].1, size: CGSize(width: 1920, height: 1080), settings: settings, isStill: true) }.modifier(Framed(frame: .gold, margin: 0, light: nil, tone: Tone())).frame(width: 1920, height: 1080))
        try? sampleFrame.uiImage?.pngData()?.write(to: folder.appending(path: "tv-rahmen.png"))
        if let s = await composeCompare() { log.append("vergleich: \(s.label.text)") } else { log.append("vergleich: kein Paar") }
        try? log.joined(separator: "\n").data(using: .utf8)?.write(to: folder.appending(path: "fertig"))
        isActive = false
    }
}
#endif
