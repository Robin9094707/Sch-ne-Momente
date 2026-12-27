import Photos
import SwiftUI

/// Die Regie. Stellt Folien auf Vorrat zusammen und sorgt dafür, dass immer pünktlich etwas Neues kommt –
/// auch ohne Internet: Dann entsteht sofort eine neue Collage aus bereits geladenen Bildern.
@MainActor @Observable final class ShowEngine {
    private(set) var current: Slide?
    /// Liegt noch unter der neuen Folie, bis deren Übergang fertig ist.
    private(set) var outgoing: Slide?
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
            music.apply(settings)
            guard isActive else { return }
            if settings.photosPerCollage != oldValue.photosPerCollage || settings.styles != oldValue.styles || settings.effects != oldValue.effects || settings.effectFrequency != oldValue.effectFrequency { discardStock() }
            if settings.order != oldValue.order || settings.fromYear != oldValue.fromYear || settings.toYear != oldValue.toYear || settings.videos != oldValue.videos { Task { await arrange(); discardStock() } }
        }
    }
    /// Größe des Ausgabebildschirms in Pixeln (Fernseher oder Gerät).
    @ObservationIgnored var canvas = CGSize(width: 1920, height: 1080)
    @ObservationIgnored var namesOn: ([PHAsset]) async -> [String] = { _ in [] }

    let captions = CaptionService()
    let music = MusicPlayer()
    let sessions = SessionStore()
    let index: IndexCenter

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
    private var sinceVideo = 3
    private var recentTitles: [String] = []
    private var resuming: [String] = []

    init(index: IndexCenter) { self.index = index }

    // MARK: Steuerung

    func start(_ assets: [PHAsset], clips: [String: Set<Int>], session new: ShowSession) {
        end()
        guard !assets.isEmpty else { problem = "Hier gibt es noch keine passenden Fotos."; return }
        isActive = true; isPaused = false; problem = nil; shown = 0; sinceVideo = 3; lastPlace = nil
        pool = assets; clipFilter = clips
        resuming = new.last
        session = new
        session?.total = eligible().count
        sessions.update(session!)
        music.start(settings)
        tasks = [Task { await arrange(); await produce() }, Task { await direct() }]
    }

    /// Hält an und merkt sich die Stelle.
    func stop() {
        end()
        Task { await sessions.save() }
    }

    private func end() {
        tasks.forEach { $0.cancel() }
        tasks = []; ready = []; history = []; pool = []; moments = []; queued = []; reserve = []; generation += 1
        isActive = false; endsAt = nil; isCatchingUp = false
        current = nil; outgoing = nil; session = nil
        captions.cancel()
        music.stop()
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

    func togglePause() {
        isPaused.toggle()
        if isPaused { heldFor = Date.now.timeIntervalSince(slideStarted) } else { slideStarted = Date.now - heldFor }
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

    func setTimer(minutes: Int?) { endsAt = minutes.map { Date.now.addingTimeInterval(Double($0) * 60) } }
    func dismissProblem() { problem = nil }

    // MARK: Vorrat

    private func discardStock() { ready.removeAll(); generation += 1; queued = session?.seen ?? [] }

    private func eligible() -> [PHAsset] {
        pool.filter { a in
            if sessions.blocked.contains(a.localIdentifier) { return false }
            if settings.fromYear > 0 || settings.toYear > 0 {
                guard let d = a.creationDate else { return false }
                let y = Calendar.current.component(.year, from: d)
                if settings.fromYear > 0, y < settings.fromYear { return false }
                if settings.toYear > 0, y > settings.toYear { return false }
            }
            if a.mediaType == .video { return settings.videos != .off && !clips(of: a).isEmpty }
            return !(settings.skipDocuments && index.insights[a.localIdentifier]?.isDocument == true)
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
        let list = await Moments.arrange(open, order: settings.order)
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
                if failures == 8, current == nil, reserve.isEmpty { problem = "Die Fotos lassen sich gerade nicht aus iCloud laden. Prüfe bitte die Internetverbindung." }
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
        let isFirst = current == nil && ready.isEmpty
        return await withCheckedContinuation { c in
            let once = Once(c)
            let work = Task { once.resume(await compose(isFirst: isFirst)) }
            Task { try? await Task.sleep(for: .seconds(isFirst ? 8 : 35)); if once.isOpen { work.cancel(); once.resume([]) } }
        }
    }

    /// Gibt bei Speichermangel die Reserve frei, behält aber genug zum Weiterspielen.
    func trimMemory() { reserve = reserve.suffix(3); if ready.count > 1 { ready.removeLast(ready.count - 1) } }

    private func direct() async {
        while !Task.isCancelled {
            if let end = endsAt {
                if Date.now >= end { stop(); return }
                if end.timeIntervalSinceNow < 20 { music.fadeAway(end.timeIntervalSinceNow) }
            }
            if let slide = current {
                if !isPaused, Date.now.timeIntervalSince(slideStarted) >= slide.duration(settings.duration) { advance() }
            } else if !ready.isEmpty { show(ready.removeFirst()) }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// Geht immer sofort weiter: mit einer fertigen Folie, sonst mit einer neuen Collage aus dem Vorrat.
    private func advance() {
        if !ready.isEmpty { isCatchingUp = false; show(ready.removeFirst()) } else if let spare = improvise() { isCatchingUp = true; show(spare) }
    }

    private func improvise() -> Slide? {
        guard !reserve.isEmpty else { return nil }
        let count = min(reserve.count, settings.photosPerCollage > 0 ? settings.photosPerCollage : [1, 2, 3, 4].randomElement()!)
        let items = Array(reserve.shuffled().prefix(count))
        let source = history.last { s in s.items.contains { $0.id == items[0].id } }
        return Slide(content: .photos(pickStyle(items)), items: items, backdrop: source?.backdrop ?? current?.backdrop, tone: source?.tone ?? Tone(), showsInfo: false, assetIDs: [], mood: current?.mood ?? .calm)
    }

    private func show(_ slide: Slide) {
        problem = nil
        slideStarted = .now; heldFor = 0; shown += 1
        slide.order = shown
        let wanted = settings.moodDirects ? SlideTransition.matching(slide.mood) : Array(settings.transitions)
        slide.transition = Director.pick(settings.transitions, preferring: wanted, avoiding: lastTransitions) ?? .fade
        lastTransitions = (lastTransitions + [slide.transition]).suffix(2)
        history.append(slide)
        if history.count > 5 { history.removeFirst() }
        reserve = (reserve + slide.items.filter { i in !reserve.contains { $0.id == i.id } }).suffix(8)
        outgoing = current?.id == slide.id ? nil : current
        current = slide
        Task { try? await Task.sleep(for: .seconds(slide.transition.duration + 0.8)); if current?.id == slide.id { outgoing = nil } }
        music.follow(slide.mood)
        if case .clip = slide.content { music.duck(settings.clipSound) } else { music.duck(false) }
        if !slide.assetIDs.isEmpty, session != nil { session!.markSeen(slide.assetIDs, showing: slide.items.isEmpty ? nil : slide.items.map(\.id)); sessions.update(session!) }
    }

    // MARK: Zusammenstellen

    private func pickStyle(_ items: [SlideItem]) -> CollageStyle {
        let allowed = CollageStyle.allCases.filter { settings.styles.contains($0) }
        if items.count == 1 {
            let single = allowed.filter { $0 == .hero || $0 == .prints || $0 == .editorial }
            return allowed.contains(.hero) && Double.random(in: 0..<1) < 0.75 ? .hero : single.randomElement() ?? .hero
        }
        var options = allowed.filter { $0 != .hero }
        if items.count < 3 { options.removeAll { $0 == .film } }
        if items.count > 6 { options.removeAll { $0 == .gallery || $0 == .prints } }
        let fresh = options.filter { !lastStyles.contains($0) }
        let style = (fresh.isEmpty ? options : fresh).randomElement() ?? .mosaic
        lastStyles = (lastStyles + [style]).suffix(min(2, max(0, options.count - 1)))
        return style
    }

    /// Nächste Fotos – oder ein Video, wenn gerade eines passt.
    private func takeCandidates(_ wanted: Int) async -> [PHAsset] {
        if moments.isEmpty { await arrange() }
        var out: [PHAsset] = []
        let mixes = settings.photosPerCollage > 0 || settings.order == .random
        while out.count < wanted, !moments.isEmpty {
            guard let first = moments[0].first else { moments.removeFirst(); continue }
            if first.mediaType == .video {
                if !out.isEmpty { break }
                moments[0].removeFirst()
                if sinceVideo < settings.videos.spacing {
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
        var count = settings.photosPerCollage > 0 ? settings.photosPerCollage : isFirst ? 3 : [1, 1, 2, 3, 3, 4, 4, 5, 5, 6].randomElement()!
        let extra = settings.smartSelection && !isFirst ? max(1, count / 2) : 0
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
            return (settings.smartSelection ? a.score : 0) + (candidates[i].isFavorite ? 0.6 : 0) - (a.isDocument ? 1.5 : 0)
        }
        var chosen = judged.keys.sorted { (rank($0), -$0) > (rank($1), -$1) }
        if settings.skipDocuments { let good = chosen.filter { judged[$0]?.0.isDocument != true }; if !good.isEmpty { chosen = good } }
        count = min(count, chosen.count)
        guard count > 0 else { return [] }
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
        let effect = !isFirst && Double.random(in: 0..<1) < settings.effectFrequency.chance ? Director.pick(settings.effects, preferring: PhotoEffect.matching(mood), avoiding: []) : nil
        var items: [SlideItem] = []
        for i in chosen {
            guard var image = loaded[i]?.image else { continue }
            if let effect { image = await PhotoAnalyzer.apply(effect, to: image) }
            items.append(SlideItem(asset: candidates[i], image: image, focus: judged[i]?.0.focus))
        }
        guard !items.isEmpty else { return [] }
        let style = pickStyle(items)
        async let backdrop = PhotoAnalyzer.backdrop(lead.1)
        let cutout = style == .hero && settings.depth && !isFirst ? await PhotoAnalyzer.cutout(items[0].image) : nil
        let info = await makeInfo(assets, isFirst: isFirst)
        let showsInfo = switch settings.info { case .always: true; case .off: false; case .sometimes: Int.random(in: 0..<3) == 0 }
        let atmosphere = Double.random(in: 0..<1) < settings.atmosphere.chance ? Atmosphere.matching(mood, tags: tags) : nil
        let slide = Slide(content: .photos(style), items: items, backdrop: await backdrop, tone: lead.0.tone, showsInfo: showsInfo, cutout: cutout,
                          assetIDs: items.map(\.id) + dropped, date: date, info: info, mood: mood, atmosphere: atmosphere)
        return (isFirst ? [] : await flight(to: assets, info: info)) + [slide]
    }

    /// Kartenflug, wenn die Reise an einen neuen Ort führt.
    private func flight(to assets: [PHAsset], info: SlideInfo) async -> [Slide] {
        guard let location = assets.compactMap(\.location).first else { return [] }
        let isNew = lastPlace.map { $0.distance(from: location) > 25_000 } ?? true
        guard isNew, settings.showPlaces, let name = Places.shared.known(location.coordinate) else { return [] }
        lastPlace = location
        // Lädt schon die kleine Karte nicht, fehlt das Netz – dann lieber kein Flug.
        guard Double.random(in: 0..<1) < settings.mapFlights.chance, let poster = await Places.shared.map(location.coordinate) else { return [] }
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
        let range = CMTimeRange(start: CMTime(seconds: clip.start, preferredTimescale: 600), duration: CMTime(seconds: min(clip.length, settings.clipLength), preferredTimescale: 600))
        var backdrop: UIImage?
        if let still { backdrop = await PhotoAnalyzer.backdrop(still) }
        return Slide(content: .clip(ClipPlayback(asset: asset, range: range, aspect: abs(real.width) / max(1, abs(real.height)))), items: still.map { [SlideItem(asset: video, image: $0, focus: nil)] } ?? [], backdrop: backdrop, showsInfo: settings.info != .off,
                     assetIDs: [video.localIdentifier], date: video.creationDate, info: await makeInfo([video], isFirst: false), mood: Mood.guess(tags: [], tone: Tone(), date: video.creationDate))
    }

    // MARK: Bildinfos

    private func makeInfo(_ assets: [PHAsset], isFirst: Bool) async -> SlideInfo {
        var info = SlideInfo()
        let dates = assets.compactMap(\.creationDate).sorted()
        let when = Self.describe(dates)
        var place: String?
        if settings.showPlaces {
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
        if settings.showCamera, assets.count <= 2, assets[0].mediaType == .image, !isFirst { info.camera = await ImageLoader.shared.camera(of: assets[0]) }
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
        if settings.miniMap, let c = slide.info.coordinate, slide.showsInfo {
            Task { if let map = await Places.shared.map(c) { withAnimation(.smooth(duration: 0.8)) { slide.miniMap = map } } }
        }
        guard settings.ai != .off, slide.showsInfo, !slide.items.isEmpty else { return }
        let settings = settings, assets = slide.items.map(\.asset)
        Task {
            var facts = CaptionPrompt.Facts()
            facts.place = slide.info.coordinate == nil ? nil : slide.info.title
            facts.date = Self.describe(assets.compactMap(\.creationDate).sorted())
            if let d = slide.date { facts.daytime = ["nachts", "morgens", "mittags", "nachmittags", "abends"][[0, 0, 1, 1, 2, 3, 3, 4][Calendar.current.component(.hour, from: d) / 3]] }
            facts.names = await namesOn(assets)
            facts.faces = assets.compactMap { index.insights[$0.localIdentifier]?.faces }.max() ?? (slide.items.contains { $0.focus != nil } ? 1 : 0)
            facts.tags = Array(Set(assets.flatMap { index.insights[$0.localIdentifier]?.tags ?? [] })).sorted()
            facts.photos = assets.count
            facts.recentTitles = recentTitles
            guard let answer = await captions.caption(images: slide.items.map(\.image), facts: facts, settings: settings) else { return }
            recentTitles = (recentTitles + [answer.caption.title]).suffix(8)
            if settings.moodDirects, let mood = answer.mood { slide.mood = mood }
            withAnimation(.smooth(duration: 1)) { slide.caption = answer.caption }
        }
    }
}

#if DEBUG
extension ShowEngine {
    /// Zeigt gezielt einen Kartenflug oder einen Videoausschnitt.
    func present(_ kind: String) async {
        let all = await PhotoLibrary.everything()
        isActive = true; pool = all
        if kind == "place" {
            let c = CLLocationCoordinate2D(latitude: 41.387, longitude: 2.17)
            show(Slide(content: .place(PlaceCard(coordinate: c, name: "Barcelona, Spanien", date: "Juni 2021", seed: 1))))
        } else if let v = all.first(where: { $0.mediaType == .video }), let slide = await composeClip(v) { show(slide) } else { problem = "Kein Videoausschnitt" }
    }

    /// Rendert jeden Stil in Fernsehauflösung – zur Sichtprüfung im CI.
    func renderSamples(_ assets: [PHAsset], to folder: URL) async {
        pool = assets; isActive = true
        settings.order = .random
        var log: [String] = []
        for style in CollageStyle.allCases {
            settings.styles = [style]
            settings.photosPerCollage = style == .hero ? 1 : 4
            queued = []
            await arrange()
            guard let slide = await compose(isFirst: false).last else { log.append("\(style.rawValue): leer"); continue }
            log.append("\(style.rawValue): \(slide.items.count) Bilder, \(slide.mood.title), \(slide.info.title)")
            if let c = slide.info.coordinate { slide.miniMap = await Places.shared.map(c) }
            if style == .prints { slide.caption = Caption(title: "Ihr und das weite Land", text: "Wind im Haar und keine Eile, irgendwo anzukommen.") }
            let renderer = ImageRenderer(content: SlideView(slide: slide, size: CGSize(width: 1920, height: 1080), settings: settings, isStill: true).environment(\.locale, Locale(identifier: "de_DE")))
            try? renderer.uiImage?.pngData()?.write(to: folder.appending(path: "tv-\(style.rawValue).png"))
        }
        try? log.joined(separator: "\n").data(using: .utf8)?.write(to: folder.appending(path: "fertig"))
        isActive = false
    }
}
#endif
