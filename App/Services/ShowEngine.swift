import MapKit
import Photos
import SwiftUI

/// Die Regie: stellt laufend neue Collagen zusammen, lädt sie im Voraus und blendet sie ein.
@MainActor @Observable final class ShowEngine {
    private(set) var current: Slide?
    private(set) var isActive = false
    private(set) var isPaused = false
    private(set) var problem: String?
    private(set) var poolCount = 0
    private(set) var shownCount = 0
    var settings = ShowSettings.load() {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            music.apply(settings)
            if isActive, settings.photosPerCollage != oldValue.photosPerCollage || settings.styles != oldValue.styles { ready.removeAll(); generation += 1 }
            if isActive, settings.order != oldValue.order { Task { await arrange(reset: true) } }
        }
    }
    /// Größe des Ausgabebildschirms in Pixeln (Fernseher oder Gerät).
    @ObservationIgnored var canvas = CGSize(width: 1920, height: 1080)
    @ObservationIgnored var peopleNames: [String] = []

    let captions = CaptionService()
    let music = MusicPlayer()

    private var pool: [PHAsset] = []
    private var moments: [[PHAsset]] = []
    private var used: Set<String> = []
    private var history: [Slide] = []
    private var ready: [Slide] = []
    private var generation = 0
    private var shownSince = Date.now
    private var heldFor: TimeInterval = 0
    private var tasks: [Task<Void, Never>] = []
    private var scores: [String: PhotoAnalysis] = [:]
    private var places: [String: String] = [:]
    private var lastStyle: CollageStyle?
    #if DEBUG
    private var trace: [String] = []
    #endif

    // MARK: Steuerung

    func start(_ assets: [PHAsset]) {
        stop()
        guard !assets.isEmpty else { problem = "Hier gibt es noch keine passenden Fotos."; return }
        isActive = true; isPaused = false; problem = nil; shownCount = 0; used = []
        pool = assets; poolCount = assets.count
        music.start(settings)
        tasks = [
            Task { await arrange(reset: true); await produce() },
            Task { await direct() },
        ]
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks = []; ready = []; history = []; pool = []; moments = []; generation += 1
        isActive = false
        current = nil
        captions.cancel()
        music.stop()
    }

    /// Neue Treffer aus der laufenden Gesichtsanalyse einreihen.
    func extend(_ assets: [PHAsset]) {
        guard isActive, assets.count > pool.count else { return }
        pool = assets; poolCount = assets.count
        Task { await arrange(reset: false) }
    }

    func next() { if let s = ready.first { ready.removeFirst(); show(s) } }

    func previous() {
        guard history.count > 1 else { return }
        ready.insert(history.removeLast(), at: 0)
        show(history.removeLast())
    }

    func togglePause() {
        isPaused.toggle()
        if isPaused { heldFor = Date.now.timeIntervalSince(shownSince) } else { shownSince = Date.now - heldFor }
        music.setPaused(isPaused)
    }

    func dismissProblem() { problem = nil }

    func skipMoment() { if !moments.isEmpty { moments.removeFirst() }; ready.removeAll(); generation += 1 }

    // MARK: Ablauf

    private func arrange(reset: Bool) async {
        let fresh = pool.filter { !used.contains($0.localIdentifier) }
        let list = await Moments.arrange(fresh, order: settings.order)
        guard isActive else { return }
        moments = list
        if reset { ready.removeAll(); generation += 1 }
    }

    private func produce() async {
        var failures = 0
        while !Task.isCancelled {
            guard ready.count < 2 else { try? await Task.sleep(for: .milliseconds(250)); continue }
            let g = generation
            if let slide = await compose(isFirst: current == nil && ready.isEmpty) {
                failures = 0
                guard g == generation, !Task.isCancelled else { continue }
                ready.append(slide)
                describe(slide)
            } else {
                failures += 1
                if failures >= 6 {
                    if current == nil { problem = "Die Fotos lassen sich gerade nicht aus iCloud laden. Prüfe bitte die Internetverbindung." }
                    try? await Task.sleep(for: .seconds(5))
                }
            }
        }
    }

    private func direct() async {
        while !Task.isCancelled {
            let due = current == nil || (!isPaused && Date.now.timeIntervalSince(shownSince) >= settings.duration)
            if due, !ready.isEmpty { show(ready.removeFirst()) }
            try? await Task.sleep(for: .milliseconds(120))
        }
    }

    private func show(_ slide: Slide) {
        problem = nil
        shownSince = .now; heldFor = 0; shownCount += 1
        history.append(slide)
        if history.count > 4 { history.removeFirst() }
        withAnimation(.smooth(duration: 1.6)) { current = slide }
        music.follow(tone: slide.tone, date: slide.items.first?.asset.creationDate)
    }

    // MARK: Zusammenstellen

    private func pickCount() -> Int {
        if settings.photosPerCollage > 0 { return settings.photosPerCollage }
        return [1, 2, 3, 3, 4, 4, 5, 5, 6].randomElement()!
    }

    private func pickStyle(count: Int) -> CollageStyle {
        let allowed = CollageStyle.allCases.filter { settings.styles.contains($0) }
        if count == 1, settings.photosPerCollage == 1 || allowed.isEmpty || allowed.contains(.hero) { return .hero }
        var options = allowed.filter { $0 != .hero || settings.photosPerCollage == 0 }
        if options.isEmpty { options = [.mosaic] }
        if options.count > 1 { options.removeAll { $0 == lastStyle } }
        return options.randomElement()!
    }

    private func takeCandidates(_ wanted: Int) async -> [PHAsset] {
        if moments.isEmpty {
            used.removeAll() // Alles gezeigt: von vorn, neu gemischt.
            await arrange(reset: false)
        }
        var out: [PHAsset] = []
        let mixes = settings.photosPerCollage > 0 || settings.order == .random
        while out.count < wanted, !moments.isEmpty {
            let take = min(wanted - out.count, moments[0].count)
            out += moments[0].prefix(take)
            moments[0].removeFirst(take)
            if moments[0].isEmpty { moments.removeFirst() }
            if !mixes { break } // Ein Moment bleibt unter sich.
        }
        out.forEach { used.insert($0.localIdentifier) }
        return out
    }

    private func compose(isFirst: Bool) async -> Slide? {
        var count = isFirst && settings.photosPerCollage == 0 ? 3 : pickCount()
        let candidates = await takeCandidates(isFirst ? count : count + max(1, count / 2))
        guard !candidates.isEmpty else { return nil }

        // 1. Kleine Vorschauen beurteilen – die liegen meist schon auf dem Gerät.
        let known = scores
        let judged = await withTaskGroup(of: (Int, PhotoAnalysis?, UIImage?).self) { group in
            for (i, a) in candidates.enumerated() {
                group.addTask {
                    guard let r = await ImageLoader.shared.load(a, maxPixel: 640, timeout: isFirst ? 5 : 10) else { return (i, nil, nil) }
                    if let hit = known[a.localIdentifier] { return (i, hit, r.image) }
                    return (i, await PhotoAnalyzer.analyze(r.image), r.image)
                }
            }
            return await group.reduce(into: [Int: (PhotoAnalysis, UIImage)]()) { if let a = $1.1, let p = $1.2 { $0[$1.0] = (a, p) } }
        }
        for (i, v) in judged { scores[candidates[i].localIdentifier] = v.0 }
        func rank(_ i: Int) -> Float {
            guard let a = judged[i]?.0 else { return -9 }
            return a.score + (candidates[i].isFavorite ? 0.6 : 0) - (a.isUtility ? 1.5 : 0)
        }
        var chosen = judged.keys.sorted { rank($0) > rank($1) }
        // Dokumente, Quittungen und Ähnliches nur zeigen, wenn sonst nichts da ist.
        let good = chosen.filter { judged[$0]?.0.isUtility != true }
        if !good.isEmpty, good.count >= count || settings.photosPerCollage == 0 { chosen = good }
        #if DEBUG
        trace.append("gewünscht \(count), Kandidaten \(candidates.count), beurteilt \(judged.count), gut \(good.count), Pool \(pool.count), Werte \(judged.values.map { "\($0.0.score)/\($0.0.isUtility)" })")
        #endif
        count = min(count, chosen.count)
        guard count > 0 else { return nil }
        chosen = Array(chosen.prefix(count)).sorted()

        // 2. Gewinner in Bildschirmauflösung laden.
        let edge = max(canvas.width, canvas.height)
        let pixel = min(3840, edge * [1: 1.1, 2: 0.8, 3: 0.7, 4: 0.6][count, default: 0.5])
        let loaded = await withTaskGroup(of: (Int, ImageLoader.Result?).self) { group in
            for i in chosen { group.addTask { (i, await ImageLoader.shared.load(candidates[i], maxPixel: pixel, timeout: isFirst ? 6 : 20)) } }
            return await group.reduce(into: [Int: ImageLoader.Result]()) { $0[$1.0] = $1.1 }
        }
        let sharp = chosen.filter { loaded[$0]?.isFull == true }
        #if DEBUG
        trace.append("geladen \(loaded.count), scharf \(sharp.count)")
        #endif
        if !sharp.isEmpty { chosen = sharp }
        let items = chosen.compactMap { i in loaded[i].map { SlideItem(asset: candidates[i], image: $0.image, focus: judged[i]?.0.focus) } }
        guard !items.isEmpty, let best = chosen.max(by: { rank($0) < rank($1) }), let mood = judged[best] else { return nil }

        let style = pickStyle(count: items.count)
        lastStyle = style
        async let backdrop = PhotoAnalyzer.backdrop(mood.1)
        async let info = makeInfo(items, isFirst: isFirst)
        let showsInfo = switch settings.info { case .always: true; case .off: false; case .sometimes: Int.random(in: 0..<3) == 0 }
        return Slide(items: items, style: style, seed: .random(in: 0...UInt64.max), backdrop: await backdrop, tone: mood.0.tone, showsInfo: showsInfo || (style == .editorial && settings.info != .off), info: await info)
    }

    // MARK: Bildinfos

    private func makeInfo(_ items: [SlideItem], isFirst: Bool) async -> SlideInfo {
        var info = SlideInfo()
        let dates = items.compactMap(\.asset.creationDate).sorted()
        let when = Self.describe(dates)
        var place: String?
        if settings.showPlaces, let location = items.compactMap(\.asset.location).first { place = await placeName(location, wait: isFirst ? 0.8 : 3) }
        info.title = place ?? when
        info.subtitle = [place == nil ? nil : when, dates.first.flatMap(Self.ago)].compactMap { $0 }.joined(separator: "  ·  ")
        if settings.showCamera, items.count <= 2 { info.camera = await ImageLoader.shared.camera(of: items[0].asset) }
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

    static func ago(_ date: Date) -> String? {
        let c = Calendar.current
        let years = c.component(.year, from: .now) - c.component(.year, from: date)
        if c.component(.day, from: date) == c.component(.day, from: .now), c.component(.month, from: date) == c.component(.month, from: .now), years > 0 {
            return years == 1 ? "Heute vor einem Jahr" : "Heute vor \(years) Jahren"
        }
        let full = c.dateComponents([.year], from: date, to: .now).year ?? 0
        return full < 1 ? nil : full == 1 ? "vor einem Jahr" : "vor \(full) Jahren"
    }

    private func placeName(_ location: CLLocation, wait: Double) async -> String? {
        let key = String(format: "%.2f,%.2f", location.coordinate.latitude, location.coordinate.longitude)
        if let hit = places[key] { return hit.isEmpty ? nil : hit }
        guard let request = MKReverseGeocodingRequest(location: location) else { return nil }
        request.preferredLocale = Locale(identifier: "de_DE")
        let lookup = Task { () -> String? in
            guard let item = try? await request.mapItems.first else { return nil }
            return item.addressRepresentations?.cityWithContext ?? item.name
        }
        let timer = Task { try await Task.sleep(for: .seconds(wait)); request.cancel() }
        let name = await lookup.value
        timer.cancel()
        if let name { places[key] = name }
        return name
    }

    private func describe(_ slide: Slide) {
        guard settings.ai != .off, slide.showsInfo else { return }
        var facts: [String] = []
        if !slide.info.title.isEmpty { facts.append(slide.info.title) }
        if !slide.info.subtitle.isEmpty { facts.append(slide.info.subtitle) }
        if let date = slide.items.first?.asset.creationDate {
            facts.append(["nachts", "morgens", "mittags", "nachmittags", "abends"][[0, 0, 1, 1, 2, 3, 3, 4][Calendar.current.component(.hour, from: date) / 3]])
        }
        if !peopleNames.isEmpty { facts.append((peopleNames.count > 1 ? "Mögliche Personen: " : "Person: ") + peopleNames.joined(separator: ", ")) }
        let images = slide.items.prefix(2).map(\.image)
        Task {
            guard let caption = await captions.caption(images: Array(images), facts: facts, provider: settings.ai) else { return }
            withAnimation(.smooth(duration: 1)) { slide.caption = caption }
        }
    }
}

#if DEBUG
extension ShowEngine {
    /// Rendert jeden Stil in Fernsehauflösung – zur Sichtprüfung im CI.
    func renderSamples(_ assets: [PHAsset], to folder: URL) async {
        pool = assets; isActive = true
        settings.order = .random
        for style in CollageStyle.allCases {
            settings.styles = [style]
            settings.photosPerCollage = style == .hero ? 1 : 4
            await arrange(reset: true)
            guard let slide = await compose(isFirst: false) else { continue }
            if style == .prints { slide.caption = Caption(title: "Draußen sein", text: "Ein Tag voller Licht, Wasser und weitem Himmel.") }
            let renderer = ImageRenderer(content: SlideView(slide: slide, size: CGSize(width: 1920, height: 1080), isStill: true))
            try? renderer.uiImage?.pngData()?.write(to: folder.appending(path: "tv-\(style.rawValue).png"))
        }
        try? trace.joined(separator: "\n").data(using: .utf8)?.write(to: folder.appending(path: "fertig"))
        isActive = false
    }
}
#endif
