import AVFoundation
import MapKit
import SwiftUI

/// Die Leinwand – identisch auf iPhone, iPad und Fernseher, passt sich jeder Form an.
struct StageView: View {
    enum Role { case device, tv, preview }
    let show: ShowEngine
    var role = Role.device

    var body: some View {
        let settings = role == .device ? plain : tuned, isTV = role != .device
        GeometryReader { geo in
            ZStack {
                Color.black
                ForEach(layers) { slide in
                    let isCurrent = slide.id == show.current?.id, waits = slide.id == show.upcoming?.id && !isCurrent
                    StageLayer(kind: slide.transition, isLive: !waits) {
                        SlideView(slide: slide, size: geo.size, settings: settings, isPreview: role == .preview, isPaused: show.isPaused || !isCurrent, isLive: !waits,
                                  onPick: role == .device ? { show.answer($0) } : nil)
                    }
                    .transition(.identity)
                    .zIndex(waits ? -1 : Double(slide.order))
                }
            }
            .scaleEffect(show.lens.scale, anchor: show.lens.anchor)
            .animation(.interactiveSpring(duration: 0.35), value: show.lens)
            if settings.evening.isOn() { Color(red: 0.55, green: 0.25, blue: 0.05).opacity(0.22).blendMode(.multiply); Color.black.opacity(0.18) }
            if show.current != nil {
                if isTV { ScreenOverlay(show: show, settings: settings, size: geo.size, isPreview: role == .preview) } else if settings.showClock { ClockView(size: geo.size) }
            }
            ReactionsView(reactions: show.reactions)
            if isTV, settings.tvBrightness < 1 { Color.black.opacity(1 - settings.tvBrightness).allowsHitTesting(false) }
        }
        .clipped()
        .modifier(Framed(frame: role == .tv ? settings.tvFrame : .none, margin: role == .tv ? settings.tvMargin : 0, light: show.current?.backdrop, tone: show.current?.tone ?? Tone()))
        .ignoresSafeArea()
    }

    private var tuned: ShowSettings { var s = show.live; s.textSize = s.tvTextSize; return s }
    /// Schrift und Tafeln für den Fernseher gelten nicht auf dem Gerät.
    private var plain: ShowSettings { var s = show.live; let d = ShowSettings(); s.tvSide = d.tvSide; s.tvBack = d.tvBack; s.tvFont = d.tvFont; return s }

    /// Die Vorschau auf dem iPhone baut nichts vorab auf, das schont den Akku.
    private var layers: [Slide] {
        var seen: Set<UUID> = []
        return (show.outgoing + [show.current, role == .preview ? nil : show.upcoming].compactMap { $0 }).filter { seen.insert($0.id).inserted }
    }
}

/// Rahmen um das Fernsehbild. Das Bild wird dafür verkleinert, damit nichts davon verdeckt wird.
struct Framed: ViewModifier {
    let frame: ScreenFrame
    let margin: Double
    let light: UIImage?
    let tone: Tone
    func body(content: Content) -> some View {
        let inset = margin + frame.width
        if inset <= 0 { content.background(.black) } else {
            GeometryReader { g in
                ZStack {
                    switch frame {
                    case .none: AmbientBackground(isTV: true)
                    case .glow:
                        tone.color
                        if let light { Image(uiImage: light).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).brightness(0.22).saturation(1.7).clipped().id(light).transition(.opacity) }
                    case .mat:
                        LinearGradient(colors: [Color(red: 0.98, green: 0.97, blue: 0.94), Color(red: 0.9, green: 0.88, blue: 0.83)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    case .gold:
                        LinearGradient(colors: [Color(red: 0.93, green: 0.76, blue: 0.42), Color(red: 0.55, green: 0.36, blue: 0.13), Color(red: 0.98, green: 0.85, blue: 0.55), Color(red: 0.48, green: 0.3, blue: 0.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                    if frame == .mat || frame == .gold {
                        Rectangle().strokeBorder(.black.opacity(frame == .gold ? 0.55 : 0.28), lineWidth: g.size.width * 0.003).scaleEffect(1 - inset * 2 + 0.006)
                    }
                    content.clipShape(.rect(cornerRadius: frame == .glow ? g.size.width * 0.018 : 0, style: .continuous))
                        .shadow(color: .black.opacity(frame == .glow ? 0.35 : 0), radius: g.size.width * 0.012)
                        .scaleEffect(1 - inset * 2)
                }
                .animation(.smooth(duration: 1.8), value: light)
            }
            .background(.black)
        }
    }
}

/// Was auf dem Fernseher über den Bildern liegt: Stimmung, Uhr, Musiktitel und Fortschritt.
struct ScreenOverlay: View {
    var show: ShowEngine?
    let settings: ShowSettings
    let size: CGSize
    var isPreview = false
    /// Für die Vorschau in den Einstellungen.
    var sampleTrack: String?
    @State private var track: String?

    var body: some View {
        let unit = sqrt(size.width * size.height) / 1440
        ZStack {
            if let a = settings.tvAlways.first, !isPreview { AtmosphereView(kind: a, seed: 7) }
            if settings.tvClock != .off, !isPreview || sampleTrack != nil {
                TimelineView(.everyMinute) { t in
                    VStack(alignment: settings.tvClock == .topLeft ? .leading : .trailing, spacing: 0) {
                        Text(t.date, format: .dateTime.hour().minute()).font(.system(size: 52 * unit, weight: .light, design: settings.tvFont.design)).monospacedDigit()
                        if settings.tvDate { Text(t.date, format: .dateTime.weekday(.wide).day().month(.wide)).font(.system(size: 21 * unit, weight: .medium)).opacity(0.85) }
                    }
                }
                .foregroundStyle(.white.opacity(0.92)).shadow(color: .black.opacity(0.65), radius: 9 * unit)
                .padding(.horizontal, 60 * unit).padding(.top, 46 * unit).padding(.bottom, 54 * unit)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: settings.tvClock.alignment)
            }
            if let title = sampleTrack ?? track, !title.isEmpty, settings.tvTrack {
                Label(title, systemImage: "music.note").font(.system(size: 24 * unit, weight: .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 24 * unit).padding(.vertical, 13 * unit).background(.black.opacity(0.45), in: .capsule)
                    .padding(.horizontal, 60 * unit).padding(.top, 48 * unit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: settings.tvClock == .topLeft ? .topTrailing : .topLeading).id(title)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if settings.tvProgress, !isPreview || sampleTrack != nil {
                TimelineView(.animation(minimumInterval: 1 / 10, paused: show?.isPaused ?? true)) { t in
                    let length = show.map { $0.current?.duration($0.live.duration) ?? 1 } ?? 1, done = show.map { $0.isPaused ? 0 : min(1, max(0, t.date.timeIntervalSince($0.slideStarted) / length)) } ?? 0.4
                    Rectangle().fill(Theme.gold.opacity(0.9)).frame(width: size.width * done, height: 5 * unit).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            }
        }
        .allowsHitTesting(false)
        .task(id: show?.music.title) {
            // Der Titel erscheint nur kurz, wenn ein neues Stück beginnt.
            guard let title = show?.music.title, !isPreview else { track = nil; return }
            withAnimation(.smooth(duration: 0.8)) { track = title }
            try? await Task.sleep(for: .seconds(8))
            withAnimation(.smooth(duration: 1.2)) { track = nil }
        }
    }
}

/// Herzen und Konfetti, die vom Handy auf den Fernseher fliegen.
private struct ReactionsView: View {
    let reactions: [ShowEngine.Reaction]
    var body: some View {
        if !reactions.isEmpty {
            TimelineView(.animation) { time in
                Canvas { c, size in
                    let unit = sqrt(size.width * size.height) / 1440
                    for r in reactions {
                        let t = time.date.timeIntervalSince(r.start) / 4.2
                        guard t >= 0, t < 1 else { continue }
                        var layer = c
                        layer.opacity = min(1, (1 - t) * 2.5)
                        layer.draw(Text(r.symbol).font(.system(size: max(34, 84 * unit))), at: CGPoint(x: (r.x + sin(t * 7 + r.x * 20) * 0.025) * size.width, y: size.height * (1.05 - t * 0.95)))
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}

private struct ClockView: View {
    let size: CGSize
    var body: some View {
        let unit = sqrt(size.width * size.height) / 1440
        TimelineView(.everyMinute) { t in
            Text(t.date, format: .dateTime.hour().minute())
                .font(.system(size: max(17, 40 * unit), weight: .light, design: .serif)).foregroundStyle(.white.opacity(0.9))
                .shadow(color: .black.opacity(0.6), radius: 8 * unit)
        }
        .padding(.horizontal, 60 * unit).padding(.top, size.width > size.height ? 46 * unit : 110 * unit)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }
}

struct SlideView: View {
    let slide: Slide
    let size: CGSize
    var settings = ShowSettings()
    var isPreview = false
    var isPaused = false
    /// Erst wenn die Folie sichtbar wird, beginnen Bewegung, Kartenflug und Film.
    var isLive = true
    var onPick: ((Int) -> Void)?
    /// Für das Sichern als Bild: alles sofort im Endzustand.
    var isStill = false

    @State private var arrived = false
    @State private var drifting = false

    private var shown: Bool { isStill || arrived }
    /// Schriftmaß: 1 auf einem Full-HD-Fernseher.
    private var unit: CGFloat { sqrt(size.width * size.height) / 1440 }
    private var isWide: Bool { size.width > size.height }

    var body: some View {
        ZStack {
            switch slide.content {
            case .photos(let style):
                backdrop
                switch style {
                case .hero: hero
                case .mosaic: grid(in: size, gap: 14 * unit, margin: 14 * unit, radius: 20 * unit)
                case .prints: prints
                case .editorial: editorial
                case .film: film
                case .gallery: gallery
                case .postcard: postcard
                case .carousel: carousel
                case .cinema: cinema
                case .slices: slices
                case .ring: ring
                case .fan: fan
                case .line: line
                case .book: book
                case .float: floating
                case .spotlight: SpotlightStage(slide: slide, size: size, settings: settings, isRunning: isLive && !isPaused && !isStill)
                }
            case .place(let card): PlaceFlight(card: card, size: size, poster: slide.miniMap, isShown: !isPreview && !isStill, isLive: isLive)
            case .clip(let clip):
                backdrop
                clipStage(clip)
            case .title(let card): titleCard(card)
            case .quiz(let quiz):
                backdrop
                quizStage(quiz)
            case .puzzle(let question):
                backdrop
                puzzleStage(question)
            case .numbers(let facts):
                backdrop
                numbersStage(facts)
            case .compare(let a, let b):
                backdrop
                compareStage(a, b)
            case .years(let name, let years):
                backdrop
                yearsStage(name, years)
            }
            if let a = slide.atmosphere, !isPreview { AtmosphereView(kind: a, seed: slide.seed, isStill: isStill) }
            if slide.showsInfo, hasOverlay { overlayInfo }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .onAppear { if isLive { begin() } }
        .onChange(of: isLive) { if isLive { begin() } }
    }

    private func begin() {
        guard !arrived else { return }
        withAnimation(.smooth(duration: 1.6)) { arrived = true }
        withAnimation(.easeInOut(duration: slide.duration(settings.duration) + 4)) { drifting = true }
    }

    private var hasOverlay: Bool {
        switch slide.content {
        case .place, .title, .quiz, .compare, .years, .puzzle, .numbers: false
        case .clip: true
        case .photos(let s): ![.editorial, .postcard, .cinema, .book].contains(s)
        }
    }
    private func drift(_ amount: CGFloat) -> CGFloat { drifting ? 1 + amount * settings.zoom : 1 }

    private var backdrop: some View {
        ZStack {
            Color(red: slide.tone.red * 0.35, green: slide.tone.green * 0.35, blue: slide.tone.blue * 0.35)
            if let image = slide.backdrop {
                Image(uiImage: image).resizable().interpolation(.high).scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .scaleEffect(drifting ? 1.25 : 1.1)
                    .clipped()
            }
            Color.black.opacity(0.22)
        }
    }

    // MARK: Stile

    @ViewBuilder private var hero: some View {
        if let item = slide.items.first {
            let ratio = item.aspect / (size.width / size.height), keep = min(ratio, 1 / ratio)
            if item.aspect > 2.1, ratio > 1.15, item.faces.isEmpty {
                // Panorama: einmal langsam daran entlangfahren.
                let width = size.height * item.aspect, travel = max(0, width - size.width)
                Image(uiImage: item.image).resizable().interpolation(.high).frame(width: width, height: size.height)
                    .offset(x: isStill ? 0 : drifting ? -travel / 2 : travel / 2)
                    .frame(width: size.width, height: size.height).clipped()
            } else if keep > 0.62 {
                ZStack {
                    PhotoCell(item: item, size: size, radius: 0, zoom: drift(0.1))
                    // Tiefeneffekt: Das Motiv kommt etwas schneller näher als der Hintergrund.
                    if let cutout = slide.cutout, !item.isShrunk(in: size) {
                        PhotoCell(item: SlideItem(asset: item.asset, image: cutout, focus: item.focus, faces: item.faces), size: size, radius: 0, zoom: drift(0.15))
                    }
                }
            } else {
                // Hochformat auf dem Fernseher: ganz zeigen statt Köpfe abzuschneiden.
                let box = CGSize(width: size.width * (isWide ? 0.9 : 0.92), height: size.height * (isWide ? 0.9 : 0.8))
                let h = min(box.height, box.width / item.aspect), cell = CGSize(width: h * item.aspect, height: h)
                PhotoCell(item: item, size: cell, radius: 26 * unit, zoom: drift(0.05))
                    .shadow(color: .black.opacity(0.5), radius: 50 * unit, y: 20 * unit)
                    .scaleEffect(drifting ? 1.02 : 0.98)
                    .offset(x: isWide && slide.showsInfo ? size.width * 0.14 : 0)
            }
        }
    }

    private func grid(in area: CGSize, gap: CGFloat, margin: CGFloat, radius: CGFloat) -> some View {
        let rects = slide.layout(in: area, gap: gap, margin: margin)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(slide.items.enumerated()), id: \.element.id) { i, item in
                let r = rects[i], fromLeft = r.midX < area.width / 2
                PhotoCell(item: item, size: r.size, radius: radius, zoom: drift(0.09))
                    .shadow(color: .black.opacity(0.35), radius: 14 * unit, y: 6 * unit)
                    // Die Fotos sind vom ersten Moment an da, sie rücken nur sanft an ihren Platz.
                    .scaleEffect(shown ? 1 : 0.955)
                    .offset(x: shown ? 0 : (fromLeft ? -16 : 16) * unit, y: shown ? 0 : 18 * unit)
                    .animation(.smooth(duration: 1.5).delay(Double(i) * 0.06), value: arrived)
                    .offset(x: r.minX, y: r.minY)
            }
        }
        .frame(width: area.width, height: area.height, alignment: .topLeading)
    }

    /// Hochkant bleibt oben Platz für die Dynamic Island.
    private var textZone: CGFloat { slide.showsInfo ? (isWide ? 0.77 : 0.71) : (isWide ? 0.95 : 0.86) }

    private var prints: some View {
        let area = CGSize(width: size.width * 0.96, height: size.height * textZone)
        let rects = slide.layout(in: area, gap: 34 * unit, margin: 30 * unit)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(slide.items.enumerated()), id: \.element.id) { i, item in
                let r = rects[i], border = 14 * unit, foot = 34 * unit
                let photo = fit(item, in: CGSize(width: r.width - border * 2, height: r.height - border - foot))
                let tilt = Double((slide.seed >> UInt64(i * 5)) & 31) / 31 * 7 - 3.5
                PhotoCell(item: item, size: photo, radius: 3 * unit, zoom: drift(0.05))
                    .padding([.horizontal, .top], border).padding(.bottom, foot)
                    .background(Color(red: 0.98, green: 0.97, blue: 0.94), in: .rect(cornerRadius: 6 * unit))
                    .shadow(color: .black.opacity(0.45), radius: 26 * unit, y: 14 * unit)
                    .rotationEffect(.degrees(shown ? tilt : tilt * 2.2))
                    .scaleEffect(shown ? 1 : 1.09)
                    .animation(.spring(duration: 1.2, bounce: 0.25).delay(Double(i) * 0.1), value: arrived)
                    .position(x: r.midX, y: r.midY)
            }
        }
        .frame(width: area.width, height: area.height)
        .offset(y: slide.showsInfo ? -size.height * (isWide ? 0.105 : 0.07) : 0)
    }

    /// Gerahmte Bilder an einer dunklen Wand, jedes mit eigenem Licht.
    private var gallery: some View {
        let area = CGSize(width: size.width * 0.94, height: size.height * textZone)
        let rects = slide.layout(in: area, gap: 56 * unit, margin: 40 * unit)
        return ZStack {
            LinearGradient(colors: [Color(white: 0.17), Color(white: 0.09), Color(white: 0.04)], startPoint: .top, endPoint: .bottom)
            slide.tone.color.opacity(0.14)
            ZStack(alignment: .topLeading) {
                ForEach(Array(slide.items.enumerated()), id: \.element.id) { i, item in
                    let r = rects[i], mat = 26 * unit, frame = 7 * unit
                    let photo = fit(item, in: CGSize(width: r.width - (mat + frame) * 2, height: r.height - (mat + frame) * 2))
                    PhotoCell(item: item, size: photo, radius: 0, zoom: 1)
                        .padding(mat).background(Color(red: 0.97, green: 0.96, blue: 0.93))
                        .padding(frame).background(LinearGradient(colors: [Color(red: 0.42, green: 0.30, blue: 0.18), Color(red: 0.2, green: 0.13, blue: 0.08)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .shadow(color: .black.opacity(0.7), radius: 30 * unit, y: 22 * unit)
                        .background {
                            Ellipse().fill(RadialGradient(colors: [Color(red: 1, green: 0.9, blue: 0.72).opacity(0.3), .clear], center: .center, startRadius: 0, endRadius: photo.width * 0.9))
                                .frame(width: photo.width * 1.9, height: photo.height * 1.7).offset(y: -photo.height * 0.18).opacity(shown ? 1 : 0.25)
                                .animation(.smooth(duration: 1.6).delay(0.3 + Double(i) * 0.4), value: arrived)
                        }
                        .position(x: r.midX, y: r.midY)
                }
            }
            .frame(width: area.width, height: area.height)
            .offset(y: slide.showsInfo ? -size.height * (isWide ? 0.09 : 0.07) : 0)
            .rotation3DEffect(.degrees(isStill ? 0 : drifting ? 3 : -3), axis: (0, 1, 0), perspective: 0.5)
            .scaleEffect(drift(0.05))
        }
    }

    private func fit(_ item: SlideItem, in box: CGSize) -> CGSize {
        let h = max(1, min(box.height, box.width / item.aspect))
        return CGSize(width: max(1, h * item.aspect), height: h)
    }

    /// Langsam laufender Filmstreifen, quer oder hoch je nach Bildschirm.
    private var film: some View {
        let band = (isWide ? size.height * (slide.showsInfo ? 0.6 : 0.74) : size.width * 0.8), hole = band * 0.085, gap = 16 * unit, length = isWide ? size.width : size.height
        func extent(_ i: SlideItem) -> CGFloat { isWide ? band * min(i.aspect, 1.9) : band / max(i.aspect, 0.6) }
        let once = slide.items.reduce(0) { $0 + extent($1) + gap }
        let rounds = max(1, Int((length * 1.35 / max(once, 1)).rounded(.up))), total = once * CGFloat(rounds)
        let frames = (0..<rounds * slide.items.count).map { ($0, slide.items[$0 % slide.items.count]) }
        let layout = isWide ? AnyLayout(HStackLayout(spacing: gap)) : AnyLayout(VStackLayout(spacing: gap))
        let travel = max(0, total - length), shift = travel / 2 - (drifting || isStill ? travel : 0)
        let strip = layout {
            ForEach(frames, id: \.0) { _, item in
                PhotoCell(item: item, size: isWide ? CGSize(width: extent(item), height: band) : CGSize(width: band, height: extent(item)), radius: 8 * unit, zoom: 1)
            }
        }
        .padding(isWide ? .vertical : .horizontal, hole * 1.7)
        .background {
            Color(red: 0.07, green: 0.055, blue: 0.05)
            Canvas { c, s in
                let a = isWide ? s.width : s.height, b = isWide ? s.height : s.width, w = hole * 0.75, h = hole * 0.95
                for x in stride(from: w, to: a, by: w * 2) { for y in [hole * 0.35, b - hole * 0.35 - h] {
                    let r = isWide ? CGRect(x: x, y: y, width: w, height: h) : CGRect(x: y, y: x, width: h, height: w)
                    c.fill(Path(roundedRect: r, cornerRadius: w * 0.25), with: .color(Color(red: 0.93, green: 0.88, blue: 0.78).opacity(0.85)))
                } }
            }
        }
        .shadow(color: .black.opacity(0.6), radius: 40 * unit, y: 20 * unit)
        return Color.clear.overlay { strip.fixedSize().offset(x: isWide ? shift : 0, y: isWide ? 0 : shift).rotationEffect(.degrees(isWide ? -1.5 : 1.5)) }
            .offset(y: isWide && slide.showsInfo ? -size.height * 0.08 : 0)
    }

    /// Ansichtskarte mit Briefmarke und Poststempel.
    private var postcard: some View {
        let w = min(size.width * 0.88, size.height * (isWide ? 1.32 : 0.6)), h = isWide ? w * 0.62 : w * 1.5, pad = w * 0.03
        let photo = isWide ? CGSize(width: w * 0.6 - pad, height: h - pad * 2) : CGSize(width: w - pad * 2, height: h * 0.55), u = isWide ? w / 1300 : w / 760
        let ink = Color(red: 0.22, green: 0.2, blue: 0.27), city = slide.info.coordinate == nil ? "" : slide.info.title.components(separatedBy: ",")[0]
        let layout = isWide ? AnyLayout(HStackLayout(spacing: pad)) : AnyLayout(VStackLayout(spacing: pad))
        return layout {
            if let first = slide.items.first { PhotoCell(item: first, size: photo, radius: 4 * u, zoom: drift(0.06)) }
            VStack(alignment: .leading, spacing: 14 * u) {
                HStack(alignment: .top) {
                    Text(slide.date.map { $0.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "de_DE"))) } ?? "").font(.system(size: 21 * u, design: .serif)).padding(.top, 6 * u)
                    Spacer()
                    if let stamp = slide.items.last {
                        PhotoCell(item: stamp, size: CGSize(width: 104 * u, height: 128 * u), radius: 0, zoom: 1)
                            .padding(9 * u).background(.white).overlay { Rectangle().strokeBorder(ink.opacity(0.35), style: StrokeStyle(lineWidth: 3 * u, dash: [5 * u, 5 * u])) }
                            .overlay(alignment: .bottomLeading) {
                                ZStack {
                                    Circle().stroke(lineWidth: 2.5 * u); Circle().stroke(lineWidth: 1.5 * u).padding(9 * u)
                                    VStack(spacing: 0) { Text(city.isEmpty ? "GRUSS" : city.uppercased()).lineLimit(1).minimumScaleFactor(0.4); Text(slide.date.map { $0.formatted(.dateTime.year()) } ?? "") }.font(.system(size: 17 * u, weight: .bold)).padding(14 * u)
                                }
                                .foregroundStyle(ink.opacity(0.6)).frame(width: 118 * u, height: 118 * u).rotationEffect(.degrees(-14)).offset(x: -62 * u, y: 34 * u)
                            }
                    }
                }
                Spacer(minLength: 0)
                Text(slide.caption?.title ?? (city.isEmpty ? "Liebe Grüße!" : "Grüße aus \(city)")).font(.custom("SnellRoundhand-Bold", size: 60 * u)).minimumScaleFactor(0.5).lineLimit(3)
                ForEach(0..<3, id: \.self) { i in
                    Rectangle().fill(ink.opacity(0.25)).frame(height: 1.5 * u).padding(.top, 22 * u)
                        .overlay(alignment: .bottomLeading) { if i == 0 { Text(slide.caption?.text ?? slide.info.subtitle).font(.system(size: 22 * u, design: .serif)).italic().lineLimit(1).minimumScaleFactor(0.5).padding(.bottom, 5 * u) } }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(ink).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(pad).frame(width: w, height: h)
        .background(LinearGradient(colors: [Color(red: 0.99, green: 0.97, blue: 0.92), Color(red: 0.94, green: 0.9, blue: 0.82)], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 10 * u))
        .shadow(color: .black.opacity(0.5), radius: 40 * unit, y: 22 * unit)
        .rotationEffect(.degrees(shown ? -1.8 : -5)).scaleEffect(shown ? 1 : 1.06)
    }

    /// Bilder im Halbkreis, die langsam vorbeiziehen.
    private var carousel: some View {
        let n = slide.items.count, middle = Double(n - 1) / 2, box = CGSize(width: size.width * (isWide ? 0.4 : 0.72), height: size.height * (isWide ? 0.62 : 0.5))
        return ZStack {
            ForEach(Array(slide.items.enumerated()), id: \.element.id) { i, item in
                let place = Double(i) - middle + (isStill ? 0 : drifting ? -0.55 : 0.55), angle = place * 0.62, photo = fit(item, in: box)
                PhotoCell(item: item, size: photo, radius: 22 * unit, zoom: 1)
                    .overlay { RoundedRectangle(cornerRadius: 22 * unit, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 2 * unit) }
                    .overlay { Color.black.opacity(min(0.55, abs(place) * 0.16)).clipShape(.rect(cornerRadius: 22 * unit, style: .continuous)) }
                    .shadow(color: .black.opacity(0.55), radius: 34 * unit, y: 20 * unit)
                    .rotation3DEffect(.radians(-angle * 0.8), axis: (0, 1, 0), perspective: 0.6)
                    .scaleEffect(max(0.45, 1.08 - abs(place) * 0.17))
                    .offset(x: sin(max(-1.4, min(1.4, angle))) * size.width * (isWide ? 0.5 : 0.62))
                    .zIndex(-abs(Double(i) - middle))
            }
        }
        .frame(width: size.width, height: size.height).offset(y: slide.showsInfo ? -size.height * 0.07 : 0)
    }

    /// Breitwand mit ruhigem Untertitel.
    @ViewBuilder private var cinema: some View {
        if let item = slide.items.first {
            let bar = size.height * (isWide ? 0.115 : 0.24), area = CGSize(width: size.width, height: size.height - bar * 2)
            ZStack {
                Color.black
                PhotoCell(item: item, size: area, radius: 0, zoom: drift(0.14))
                VStack(spacing: 4 * unit) {
                    Text(slide.caption?.title ?? slide.info.title).font(.system(size: max(19, 38 * unit) * settings.textSize.factor, weight: .medium, design: .serif)).lineLimit(1)
                    Text(slide.caption == nil ? slide.info.subtitle : [slide.info.title, slide.info.subtitle].filter { !$0.isEmpty }.joined(separator: "  ·  ")).font(.system(size: max(12, 21 * unit) * settings.textSize.factor)).opacity(0.65).lineLimit(isWide ? 1 : 2).multilineTextAlignment(.center)
                }
                .foregroundStyle(.white).minimumScaleFactor(0.6).padding(.horizontal, 50 * unit).frame(height: bar)
                .opacity(slide.showsInfo ? 1 : 0).frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
    }

    // MARK: Besondere Folien

    private func titleCard(_ card: TitleCard) -> some View {
        ZStack {
            MeshGradient(width: 3, height: 3, points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [drifting ? 0.62 : 0.38, drifting ? 0.42 : 0.58], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
                         colors: [Theme.night[0], Theme.night[3], Theme.night[0], Theme.night[1], Theme.night[2], Theme.night[1], Theme.night[3], Theme.night[1], Theme.night[3]])
            if let poster = slide.poster {
                Image(uiImage: poster).resizable().scaledToFill().frame(width: size.width, height: size.height).scaleEffect(drift(0.1)).clipped()
                    .overlay { LinearGradient(colors: [.black.opacity(0.35), .black.opacity(0.62)], startPoint: .top, endPoint: .bottom) }.transition(.opacity)
            }
            VStack(spacing: 22 * unit) {
                if card.isOpening { Image(systemName: "sparkles").font(.system(size: max(22, 46 * unit), weight: .light)).foregroundStyle(Theme.gold) }
                Text(card.title).font(.system(size: max(36, 116 * unit), weight: .semibold, design: .serif)).multilineTextAlignment(.center).minimumScaleFactor(0.4).lineLimit(3)
                    .tracking(shown ? 0 : -1.5 * unit)
                Capsule().fill(Theme.gold).frame(width: shown ? 150 * unit : 0, height: max(2, 4 * unit))
                if !card.subtitle.isEmpty { Text(card.subtitle).font(.system(size: max(16, 34 * unit), weight: .medium)).opacity(0.85).multilineTextAlignment(.center) }
            }
            .foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 14 * unit).padding(.horizontal, 90 * unit)
            .scaleEffect(shown ? 1 : 0.94)
        }
    }

    @ViewBuilder private func quizStage(_ quiz: Quiz) -> some View {
        let photo = slide.items.first.map { fit($0, in: isWide ? CGSize(width: size.width * 0.58, height: size.height * 0.84) : CGSize(width: size.width * 0.9, height: size.height * 0.42)) } ?? .zero
        let layout = isWide ? AnyLayout(HStackLayout(spacing: 64 * unit)) : AnyLayout(VStackLayout(spacing: 60 * unit))
        layout {
            if let item = slide.items.first {
                PhotoCell(item: item, size: photo, radius: 26 * unit, zoom: drift(0.05)).shadow(color: .black.opacity(0.5), radius: 40 * unit, y: 18 * unit)
            }
            VStack(alignment: .leading, spacing: 24 * unit) {
                Text(quiz.question).font(.system(size: max(26, 58 * unit), weight: .semibold, design: .serif)).minimumScaleFactor(0.6)
                ForEach(Array(quiz.options.enumerated()), id: \.offset) { i, option in
                    let right = slide.isRevealed && i == quiz.answer, wrong = slide.isRevealed && slide.picked == i && !right
                    Button { onPick?(i) } label: {
                        HStack {
                            Text(option).font(.system(size: max(19, 38 * unit), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.5)
                            Spacer()
                            if right { Image(systemName: "checkmark.circle.fill") } else if wrong { Image(systemName: "xmark.circle.fill") }
                        }
                        .font(.system(size: max(20, 38 * unit)))
                        .foregroundStyle(right ? .black : .white)
                        .padding(.horizontal, 34 * unit).frame(maxWidth: isWide ? 560 * unit : .infinity).frame(height: max(52, 100 * unit))
                        .background(right ? AnyShapeStyle(Theme.gold) : wrong ? AnyShapeStyle(Color.red.opacity(0.55)) : AnyShapeStyle(.white.opacity(0.16)), in: .rect(cornerRadius: 28 * unit, style: .continuous))
                        .opacity(slide.isRevealed && !right && !wrong ? 0.45 : 1).scaleEffect(right ? 1.05 : 1)
                    }
                    .buttonStyle(.plain).allowsHitTesting(onPick != nil && !slide.isRevealed)
                }
            }
            .foregroundStyle(.white).shadow(color: .black.opacity(0.35), radius: 8 * unit)
        }
        .padding(50 * unit)
    }

    private func compareStage(_ a: String, _ b: String) -> some View {
        // Beide Fotos stoßen direkt aneinander, sonst stünde ein dunkler Streifen mitten im Bild.
        let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        let cell = isWide ? CGSize(width: size.width / 2, height: size.height) : CGSize(width: size.width, height: size.height / 2)
        return ZStack {
            layout {
                ForEach(Array(zip(slide.items, [a, b]).enumerated()), id: \.offset) { i, pair in
                    PhotoCell(item: pair.0, size: cell, radius: 0, zoom: drift(0.09))
                        .overlay(alignment: isWide ? .bottom : i == 0 ? .topLeading : .bottomLeading) {
                            Text(pair.1).font(.system(size: max(40, 104 * unit), weight: .semibold, design: .serif)).foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 16 * unit)
                                .padding(.horizontal, 44 * unit).padding(.vertical, isWide ? 40 * unit : 130 * unit)
                        }
                }
            }
            Rectangle().fill(.white.opacity(0.9)).frame(width: isWide ? 5 * unit : size.width, height: isWide ? size.height : 5 * unit)
            VStack(spacing: 4 * unit) {
                Text("Damals und heute").font(.system(size: max(17, 32 * unit), weight: .semibold, design: .serif))
                if !slide.info.subtitle.isEmpty { Text(slide.info.subtitle).font(.system(size: max(12, 20 * unit))).opacity(0.75) }
            }
            .foregroundStyle(.white).padding(.horizontal, 34 * unit).padding(.vertical, 18 * unit).background(.black.opacity(0.6), in: .capsule)
            .frame(maxHeight: .infinity, alignment: isWide ? .top : .center).padding(.top, isWide ? 44 * unit : 0)
        }
    }

    /// Schräg geschnittene Bahnen, die ohne dunkle Fugen aneinanderstoßen.
    private var slices: some View {
        let n = CGFloat(slide.items.count), span = isWide ? size.width : size.height, cross = isWide ? size.height : size.width, lean = cross * 0.2, step = span / max(1, n)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(slide.items.enumerated()), id: \.element.id) { i, item in
                let isFirst = i == 0, isLast = i == slide.items.count - 1, lo = isFirst ? 0 : step * CGFloat(i) - lean / 2, hi = isLast ? span : step * CGFloat(i + 1) + lean / 2
                let shape = Slant(a: isFirst ? 0 : lean, b: hi - lo + (isLast ? 0 : 1), c: isLast ? hi - lo : hi - lo - lean + 1, d: 0, isWide: isWide)
                PhotoCell(item: item, size: isWide ? CGSize(width: hi - lo, height: cross) : CGSize(width: cross, height: hi - lo), radius: 0, zoom: i % 2 == 0 ? drift(0.1) : 1.1 / drift(0.1), inset: isWide ? CGSize(width: lean * 0.8, height: 0) : CGSize(width: 0, height: lean * 0.8))
                    .clipShape(shape)
                    .offset(x: isWide ? lo : 0, y: isWide ? 0 : lo)
            }
            Path { p in
                for i in 1..<max(2, slide.items.count) where i < slide.items.count {
                    let x = step * CGFloat(i)
                    p.move(to: isWide ? CGPoint(x: x + lean / 2, y: 0) : CGPoint(x: 0, y: x + lean / 2)); p.addLine(to: isWide ? CGPoint(x: x - lean / 2, y: cross) : CGPoint(x: cross, y: x - lean / 2))
                }
            }
            .stroke(.white.opacity(0.92), lineWidth: 7 * unit)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// Runde Bilder, die langsam um das schönste in der Mitte wandern.
    private var ring: some View {
        let others = Array(slide.items.dropFirst()), short = min(size.width, size.height * (slide.showsInfo ? 0.86 : 1)), big = short * (isWide ? 0.4 : 0.42), small = short * (others.count > 5 ? 0.21 : 0.25)
        // Abstand so groß, dass kein kleiner Kreis den großen verdeckt.
        let rx = isWide ? size.width * 0.34 : size.width * 0.36, ry = isWide ? short * 0.36 : size.height * 0.27
        func round(_ item: SlideItem, _ d: CGFloat, _ zoom: CGFloat) -> some View {
            PhotoCell(item: item, size: CGSize(width: d, height: d), radius: d / 2, zoom: zoom, inset: CGSize(width: d * 0.1, height: d * 0.1))
                .overlay { Circle().strokeBorder(.white.opacity(0.92), lineWidth: 6 * unit) }.shadow(color: .black.opacity(0.5), radius: 26 * unit, y: 12 * unit)
        }
        return ZStack {
            ForEach(Array(others.enumerated()), id: \.element.id) { i, item in
                let angle = Double(i) / Double(max(1, others.count)) * 2 * .pi - .pi / 2 + (isStill ? 0.2 : drifting ? 0.5 : -0.1)
                round(item, small, 1).scaleEffect(shown ? 1 : 0.8).animation(.spring(duration: 1.1, bounce: 0.3).delay(Double(i) * 0.09), value: arrived)
                    .modifier(Orbit(angle: angle, rx: rx, ry: ry))
            }
            if let first = slide.items.first { round(first, big, drift(0.08)).scaleEffect(drifting ? 1.04 : 0.98) }
        }
        .frame(width: size.width, height: size.height).offset(y: slide.showsInfo ? -size.height * 0.06 : 0)
    }

    /// Fotokarten wie in einer Hand, die sich langsam auffächert.
    private var fan: some View {
        let n = slide.items.count, middle = Double(n - 1) / 2
        // Die Karten berühren sich nur am Rand, damit keine das Gesicht auf der nächsten verdeckt.
        // Auch ganz aufgefächert bleiben die äußeren Karten im Bild.
        let step = min(isWide ? 0.225 : 0.32, (isWide ? 0.7 : 0.58) / Double(max(1, n - 1))), box = CGSize(width: size.width * step * 0.92, height: size.height * (isWide ? 0.56 : 0.4))
        return ZStack {
            ForEach(Array(slide.items.enumerated()), id: \.element.id) { i, item in
                let place = Double(i) - middle, open = shown ? (drifting ? 1.12 : 0.92) : 0.35, photo = fit(item, in: box)
                PhotoCell(item: item, size: photo, radius: 10 * unit, zoom: 1)
                    .padding(12 * unit).background(Color(red: 0.99, green: 0.98, blue: 0.95), in: .rect(cornerRadius: 16 * unit, style: .continuous))
                    .shadow(color: .black.opacity(0.45), radius: 24 * unit, y: 12 * unit)
                    .rotationEffect(.degrees(place * 5 * open))
                    .offset(x: place * size.width * step * min(1.03, open), y: place * place * 16 * unit)
                    .animation(.spring(duration: 1.4, bounce: 0.2).delay(Double(i) * 0.05), value: arrived)
            }
        }
        .frame(width: size.width, height: size.height).offset(y: slide.showsInfo ? -size.height * 0.08 : 0)
    }

    /// Abzüge an einer Leine, die sacht im Wind schaukeln.
    private var line: some View {
        let perRow = isWide ? 6 : 2, count = slide.items.count, rows = max(1, (count + perRow - 1) / perRow), height = size.height * textZone / CGFloat(rows)
        return ZStack(alignment: .topLeading) {
            ForEach(0..<rows, id: \.self) { row in
                let part = Array(slide.items.enumerated().dropFirst(row * perRow).prefix(perRow)), n = CGFloat(max(1, part.count)), top = height * CGFloat(row) + height * (rows == 1 ? 0.1 : 0.12), sag = height * 0.09
                Path { p in p.move(to: CGPoint(x: -10, y: top)); p.addQuadCurve(to: CGPoint(x: size.width + 10, y: top), control: CGPoint(x: size.width / 2, y: top + sag * 2)) }
                    .stroke(Color(red: 0.93, green: 0.87, blue: 0.75), style: StrokeStyle(lineWidth: 5 * unit, lineCap: .round)).shadow(color: .black.opacity(0.5), radius: 6 * unit, y: 5 * unit)
                ForEach(part, id: \.element.id) { i, item in
                    let k = (CGFloat(i - row * perRow) + 0.5) / n, x = size.width * k, y = top + sag * 4 * k * (1 - k), border = 13 * unit
                    let photo = fit(item, in: CGSize(width: size.width * 0.94 / n - border * 4, height: height * (rows == 1 ? 0.7 : 0.66))), sway = (i % 2 == 0 ? 1.0 : -1.0) * (isStill ? 1 : drifting ? 2.4 : -2)
                    VStack(spacing: 0) {
                        Capsule().fill(LinearGradient(colors: [Color(red: 0.85, green: 0.65, blue: 0.4), Color(red: 0.6, green: 0.42, blue: 0.22)], startPoint: .top, endPoint: .bottom)).frame(width: 13 * unit, height: 48 * unit).zIndex(1).offset(y: 12 * unit)
                        PhotoCell(item: item, size: photo, radius: 2 * unit, zoom: 1).padding(border).padding(.bottom, border * 1.4)
                            .background(Color(red: 0.98, green: 0.97, blue: 0.94), in: .rect(cornerRadius: 5 * unit)).shadow(color: .black.opacity(0.45), radius: 22 * unit, y: 14 * unit)
                    }
                    .fixedSize().rotationEffect(.degrees(shown ? sway : sway * 4), anchor: .top)
                    .animation(.spring(duration: 2.4, bounce: 0.5).delay(Double(i) * 0.12), value: arrived)
                    .frame(width: 1, height: 1, alignment: .top).offset(x: x, y: y - 26 * unit)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// Aufgeschlagenes Fotoalbum mit handgeschriebener Zeile.
    private var book: some View {
        let w = min(size.width * 0.9, size.height * (isWide ? 1.5 : 0.62)), h = isWide ? min(size.height * 0.88, w * 0.6) : min(size.height * 0.8, w * 1.55)
        let page = isWide ? CGSize(width: w / 2, height: h) : CGSize(width: w, height: h / 2), half = (slide.items.count + 1) / 2, ink = Color(red: 0.25, green: 0.2, blue: 0.18), u = isWide ? w / 1500 : w / 800
        let line = slide.caption?.title ?? slide.info.title
        func side(_ items: [SlideItem], _ isSecond: Bool) -> some View {
            let foot = isSecond && slide.showsInfo ? page.height * 0.2 : 0, area = CGSize(width: page.width, height: page.height - foot)
            let rects = slide.layout(in: area, gap: 34 * u, margin: 46 * u, part: isSecond ? half..<slide.items.count : 0..<half)
            return ZStack(alignment: .topLeading) {
                LinearGradient(stops: isWide
                    ? [.init(color: Color(red: 0.97, green: 0.94, blue: 0.87), location: isSecond ? 0.12 : 0), .init(color: Color(red: 0.97, green: 0.94, blue: 0.87), location: isSecond ? 1 : 0.88), .init(color: Color(red: 0.78, green: 0.72, blue: 0.62), location: 1)].map { s in isSecond ? .init(color: s.color, location: 1 - s.location) : s }.sorted { $0.location < $1.location }
                    : [.init(color: Color(red: 0.97, green: 0.94, blue: 0.87), location: 0), .init(color: Color(red: 0.93, green: 0.89, blue: 0.8), location: 1)], startPoint: isWide ? .leading : .top, endPoint: isWide ? .trailing : .bottom)
                ForEach(Array(zip(items, rects).enumerated()), id: \.element.0.id) { i, pair in
                    let photo = fit(pair.0, in: CGSize(width: pair.1.width - 16 * u, height: pair.1.height - 16 * u)), tilt = Double((slide.seed >> UInt64(i * 4 + (isSecond ? 20 : 0))) & 15) / 15 * 3 - 1.5
                    PhotoCell(item: pair.0, size: photo, radius: 0, zoom: drift(0.04)).padding(8 * u).background(.white)
                        .overlay { ForEach(0..<4, id: \.self) { c in Corner().fill(ink.opacity(0.75)).frame(width: 34 * u, height: 34 * u).rotationEffect(.degrees(Double(c) * 90)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: [.topLeading, .topTrailing, .bottomTrailing, .bottomLeading][c]) } }
                        .shadow(color: .black.opacity(0.28), radius: 9 * u, y: 5 * u).rotationEffect(.degrees(tilt))
                        .scaleEffect(shown ? 1 : 1.12).animation(.spring(duration: 1, bounce: 0.2).delay(Double(i) * 0.14 + (isSecond ? 0.25 : 0)), value: arrived)
                        .position(x: pair.1.midX, y: pair.1.midY)
                }
                if foot > 0 {
                    VStack(spacing: 2 * u) {
                        Text(line).font(.custom("SnellRoundhand-Bold", size: 58 * u)).lineLimit(1).minimumScaleFactor(0.4)
                        Text(slide.caption?.text ?? slide.info.subtitle).font(.system(size: 23 * u, design: .serif)).italic().lineLimit(2).minimumScaleFactor(0.6).opacity(0.75)
                    }
                    .multilineTextAlignment(.center).foregroundStyle(ink).padding(.horizontal, 40 * u).frame(width: page.width, height: foot).offset(y: area.height - 14 * u)
                }
            }
            .frame(width: page.width, height: page.height)
        }
        let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        return layout { side(Array(slide.items.prefix(half)), false); side(Array(slide.items.dropFirst(half)), true) }
            .clipShape(.rect(cornerRadius: 12 * u)).padding(14 * u).background(Color(red: 0.32, green: 0.16, blue: 0.12), in: .rect(cornerRadius: 20 * u))
            .shadow(color: .black.opacity(0.6), radius: 50 * unit, y: 28 * unit)
            .rotation3DEffect(.degrees(isStill ? 0 : drifting ? 0 : 7), axis: (1, 0, 0), perspective: 0.4).scaleEffect(drift(0.05))
    }

    /// Bilder auf verschiedenen Ebenen, die aneinander vorbeischweben.
    private var floating: some View {
        let area = CGSize(width: size.width * 0.96, height: size.height * textZone), rects = slide.layout(in: area, gap: 44 * unit, margin: 34 * unit)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(slide.items.enumerated()), id: \.element.id) { i, item in
                let r = rects[i], photo = fit(item, in: r.size), depth = 0.5 + Double((slide.seed >> UInt64(i * 6)) & 63) / 63, way = drifting || isStill ? 1.0 : -1.0
                PhotoCell(item: item, size: photo, radius: 18 * unit, zoom: drift(0.06))
                    .overlay { RoundedRectangle(cornerRadius: 18 * unit, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 2 * unit) }
                    .shadow(color: .black.opacity(0.5), radius: (18 + 26 * depth) * unit, y: (10 + 20 * depth) * unit)
                    .rotation3DEffect(.degrees(way * 4 * depth), axis: (0.3, i % 2 == 0 ? 1 : -1, 0), perspective: 0.6)
                    .offset(x: way * 13 * depth * unit * (i % 2 == 0 ? 1 : -1), y: way * -11 * depth * unit)
                    .scaleEffect(shown ? 1 : 0.86).opacity(shown ? 1 : 0.4)
                    .animation(.spring(duration: 1.5, bounce: 0.15).delay(Double(i) * 0.1), value: arrived)
                    .position(x: r.midX, y: r.midY)
            }
        }
        .frame(width: area.width, height: area.height)
        .offset(y: slide.showsInfo ? -size.height * (isWide ? 0.095 : 0.07) : 0)
    }

    /// Ein Bild, das sich Kachel für Kachel aufdeckt.
    private func puzzleStage(_ question: String) -> some View {
        let nx = isWide ? 8 : 5, ny = isWide ? 5 : 7, total = nx * ny, item = slide.items.first
        let photo = item.map { fit($0, in: CGSize(width: size.width * (isWide ? 0.78 : 0.92), height: size.height * (isWide ? 0.72 : 0.6))) } ?? .zero, tile = CGSize(width: photo.width / CGFloat(nx), height: photo.height / CGFloat(ny))
        // Zum Mitraten: Die letzten Kacheln fallen erst nach gut zwei Dritteln der Zeit.
        let length = slide.duration(settings.duration), step = length * 0.62 / Double(total)
        return VStack(spacing: 34 * unit) {
            Text(question).font(.system(size: max(26, 58 * unit), weight: .semibold, design: .serif)).minimumScaleFactor(0.6).lineLimit(2).multilineTextAlignment(.center)
            if let item {
                PhotoCell(item: item, size: photo, radius: 0, zoom: 1)
                    .overlay(alignment: .topLeading) {
                        ZStack(alignment: .topLeading) {
                            ForEach(0..<total, id: \.self) { i in
                                // Teilerfremde Schrittweite: jede Kachel kommt genau einmal an die Reihe.
                                let order = (i * 17 + Int(slide.seed % 40)) % total, open = isStill ? order < total / 2 : arrived
                                puzzleTile(i, row: i / nx, tile: tile, open: open)
                                    .animation(.smooth(duration: 0.8).delay(1.6 + Double(order) * step), value: arrived)
                                    .offset(x: CGFloat(i % nx) * tile.width, y: CGFloat(i / nx) * tile.height)
                            }
                        }
                    }
                    .clipShape(.rect(cornerRadius: 26 * unit, style: .continuous)).shadow(color: .black.opacity(0.5), radius: 40 * unit, y: 18 * unit)
            }
            VStack(spacing: 4 * unit) {
                Text(slide.info.title).font(.system(size: max(20, 40 * unit), weight: .semibold, design: .serif)).foregroundStyle(Theme.gold)
                if !slide.info.subtitle.isEmpty { Text(slide.info.subtitle).font(.system(size: max(14, 24 * unit), weight: .medium)).opacity(0.85) }
            }
            .lineLimit(1).minimumScaleFactor(0.5).opacity(shown ? 1 : 0).animation(.smooth(duration: 1).delay(length * 0.72), value: arrived)
        }
        .foregroundStyle(.white).shadow(color: .black.opacity(0.35), radius: 8 * unit).padding(40 * unit)
    }

    private func puzzleTile(_ i: Int, row: Int, tile: CGSize, open: Bool) -> some View {
        let base: Color = Theme.night[(i + row) % 2 + 1], color: Color = base.mix(with: slide.tone.color, by: 0.25)
        return Rectangle().fill(color)
            .overlay { Rectangle().strokeBorder(Color.white.opacity(0.09), lineWidth: unit) }
            .frame(width: tile.width + 0.5, height: tile.height + 0.5)
            .scaleEffect(open ? 0.2 : 1).rotationEffect(.degrees(open ? 40 : 0)).opacity(open ? 0 : 1)
    }

    private func numbersStage(_ facts: [Fact]) -> some View {
        let layout = isWide ? AnyLayout(HStackLayout(spacing: 90 * unit)) : AnyLayout(VStackLayout(spacing: 60 * unit))
        return ZStack {
            Color.black.opacity(0.35)
            VStack(spacing: 80 * unit) {
                Text("Eure Geschichte in Zahlen").font(.system(size: max(28, 70 * unit), weight: .semibold, design: .serif)).multilineTextAlignment(.center)
                layout {
                    ForEach(Array(facts.enumerated()), id: \.element) { i, fact in
                        VStack(spacing: 6 * unit) {
                            CountUp(value: shown ? Double(fact.value) : 0, isYear: fact.label == "seit").font(.system(size: max(44, 118 * unit), weight: .light, design: .serif)).foregroundStyle(Theme.gold)
                                .animation(.easeOut(duration: 2.6).delay(0.5 + Double(i) * 0.45), value: arrived)
                            Text(fact.label).font(.system(size: max(17, 32 * unit), weight: .medium)).opacity(0.9)
                        }
                        .fixedSize().opacity(shown ? 1 : 0).offset(y: shown ? 0 : 30 * unit).animation(.smooth(duration: 1.1).delay(0.4 + Double(i) * 0.45), value: arrived)
                    }
                }
            }
            .foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 12 * unit)
        }
    }

    /// Ein Mensch durch die Jahre, von links nach rechts.
    private func yearsStage(_ name: String, _ years: [String]) -> some View {
        let n = CGFloat(max(1, slide.items.count)), circle = isWide ? min(size.width * 0.86 / n - 26 * unit, size.height * 0.46) : min(size.height * 0.7 / n - 24 * unit, size.width * 0.42)
        let layout = isWide ? AnyLayout(HStackLayout(spacing: 26 * unit)) : AnyLayout(VStackLayout(spacing: 18 * unit))
        return VStack(spacing: 40 * unit) {
            VStack(spacing: 6 * unit) {
                Text(name).font(.system(size: max(30, 78 * unit), weight: .semibold, design: .serif)).lineLimit(1).minimumScaleFactor(0.5)
                if name != "Durch die Jahre" { Text("Durch die Jahre").font(.system(size: max(15, 30 * unit), weight: .medium)).opacity(0.8) }
            }
            layout {
                ForEach(Array(zip(slide.items, years).enumerated()), id: \.offset) { i, pair in
                    let row = isWide ? AnyLayout(VStackLayout(spacing: 16 * unit)) : AnyLayout(HStackLayout(spacing: 34 * unit))
                    row {
                        PhotoCell(item: pair.0, size: CGSize(width: circle, height: circle), radius: circle / 2, zoom: drift(0.06))
                            .overlay { Circle().strokeBorder(Theme.gold, lineWidth: 5 * unit) }
                            .shadow(color: .black.opacity(0.5), radius: 26 * unit, y: 12 * unit)
                        Text(pair.1).font(.system(size: max(22, 46 * unit), weight: .semibold, design: .serif)).monospacedDigit()
                    }
                    .scaleEffect(shown ? 1 : 0.9)
                    .animation(.spring(duration: 1, bounce: 0.3).delay(Double(i) * 0.12), value: arrived)
                }
            }
        }
        .foregroundStyle(.white).shadow(color: .black.opacity(0.3), radius: 6 * unit)
    }

    private var editorial: some View {
        let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        let photos = isWide ? CGSize(width: size.width * 0.66, height: size.height) : CGSize(width: size.width, height: size.height * 0.68)
        let words = isWide ? CGSize(width: size.width * 0.34, height: size.height) : CGSize(width: size.width, height: size.height * 0.32)
        return layout {
            if isWide {
                VStack(alignment: .leading, spacing: 34 * unit) { infoText(large: true); if slide.showsInfo { mapBadge(200 * unit) } }
                    .padding(56 * unit).frame(width: words.width, height: words.height, alignment: .leading)
            }
            grid(in: photos, gap: 12 * unit, margin: isWide ? 40 * unit : 18 * unit, radius: 14 * unit)
            if !isWide { infoText(large: true).padding(.horizontal, 44 * unit).frame(width: words.width, height: words.height, alignment: .topLeading) }
        }
    }

    /// Würde ein bildfüllender Film ein Gesicht anschneiden, läuft er lieber ganz.
    private func cutsFace(_ clip: ClipPlayback) -> Bool {
        let w = min(1, size.width / size.height / max(clip.aspect, 0.01)), h = min(1, clip.aspect / (size.width / size.height))
        let seen = CGRect(x: (1 - w) / 2, y: (1 - h) / 2, width: w, height: h).insetBy(dx: -0.002, dy: -0.002)
        return slide.items.first?.faces.contains { !seen.contains($0) } ?? false
    }

    @ViewBuilder private func clipStage(_ clip: ClipPlayback) -> some View {
        let ratio = clip.aspect / (size.width / size.height), fills = min(ratio, 1 / ratio) > 0.62 && !cutsFace(clip)
        let h = min(size.height * 0.92, size.width * 0.94 / max(clip.aspect, 0.1))
        let box = fills ? size : CGSize(width: h * clip.aspect, height: h)
        ZStack {
            // Standbild darunter, damit auch der allererste Augenblick nicht leer ist.
            if let still = slide.items.first { PhotoCell(item: still, size: box, radius: 0, zoom: 1) }
            ClipPlayer(clip: clip, isMuted: isPreview || clip.loops || !settings.clipSound, isPaused: isPaused || !isLive)
        }
            .frame(width: box.width, height: box.height)
            .clipShape(.rect(cornerRadius: fills ? 0 : 26 * unit, style: .continuous))
            .shadow(color: .black.opacity(fills ? 0 : 0.5), radius: 50 * unit, y: 20 * unit)
            .offset(x: !fills && isWide && slide.showsInfo ? size.width * 0.14 : 0)
    }

    // MARK: Text

    private var overlayInfo: some View {
        HStack(alignment: .bottom, spacing: 30 * unit) {
            // Die Uhr unten rechts braucht ihren Platz, die Karte wandert dann auf die andere Seite.
            if settings.tvSide == .right { mapBadge(isWide ? 190 * unit : 250 * unit) }
            infoText(large: false).modifier(TextPlate(isOn: settings.tvBack == .glass, unit: unit, isShown: shown)).frame(maxWidth: .infinity, alignment: settings.tvSide.frame)
            if settings.tvSide != .right { mapBadge(isWide ? 190 * unit : 250 * unit) }
        }
        .padding(.horizontal, 64 * unit)
        .padding(.bottom, isWide ? 54 * unit : 110 * unit)
        .padding(.top, 160 * unit)
        .frame(width: size.width, alignment: .leading)
        .background { if settings.tvBack == .shade { LinearGradient(colors: [.clear, .black.opacity(0.35), .black.opacity(0.72)], startPoint: .top, endPoint: .bottom) } }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    @ViewBuilder private func mapBadge(_ width: CGFloat) -> some View {
        if let map = slide.miniMap {
            Image(uiImage: map).resizable().scaledToFill().frame(width: width, height: width)
                .overlay { Circle().fill(Theme.gold).stroke(.white, lineWidth: max(1, width * 0.022)).frame(width: width * 0.12).shadow(color: .black.opacity(0.6), radius: width * 0.04) }
                .clipShape(.circle)
                .overlay { Circle().strokeBorder(.white.opacity(0.85), lineWidth: max(1.5, width * 0.018)) }
                .shadow(color: .black.opacity(0.5), radius: width * 0.1, y: width * 0.04)
                .opacity(shown ? 1 : 0).animation(.smooth(duration: 1.2).delay(1), value: arrived)
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
        }
    }

    private func infoText(large: Bool) -> some View {
        let k = settings.textSize.factor
        func font(_ size: CGFloat, _ least: CGFloat) -> CGFloat { max(isWide ? min(least, self.size.width * 0.034) : least, size * unit) * k }
        let look = settings.tvFont, side = large ? TextSide.left : settings.tvSide
        return VStack(alignment: side.column, spacing: 10 * unit) {
            if let caption = slide.caption {
                Text(caption.title).font(look.heading(font(large ? 66 : 60, 24)))
                if !caption.text.isEmpty { Text(caption.text).font(.system(size: font(29, 15), design: look.design)).italic(look == .serif || look == .script).opacity(0.92) }
                Text([slide.info.title, slide.info.subtitle].filter { !$0.isEmpty }.joined(separator: "  ·  "))
                    .font(.system(size: font(22, 12), weight: .medium)).opacity(0.75).padding(.top, 4 * unit)
            } else {
                Text(slide.info.title).font(look.heading(font(large ? 62 : 56, 24)))
                if !slide.info.subtitle.isEmpty { Text(slide.info.subtitle).font(.system(size: font(26, 13), weight: .medium)).opacity(0.85) }
            }
            if let camera = slide.info.camera {
                Label(camera, systemImage: "camera").font(.system(size: font(18, 11), weight: .medium)).opacity(0.6).padding(.top, 2 * unit)
            }
        }
        .multilineTextAlignment(side.lines)
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(settings.tvBack == .none ? 0.85 : 0.5), radius: 8 * unit, y: 2 * unit)
        .minimumScaleFactor(0.6)
        .contentTransition(.opacity)
        .opacity(shown ? 1 : 0)
        .offset(y: shown ? 0 : 24 * unit)
        .animation(.smooth(duration: 1.2).delay(0.8), value: arrived)
    }
}

/// Dunkles Glas hinter der Schrift, das sich dem Bild darunter anpasst.
private struct TextPlate: ViewModifier {
    let isOn: Bool
    let unit: CGFloat
    let isShown: Bool
    func body(content: Content) -> some View {
        if isOn {
            content.padding(.horizontal, 36 * unit).padding(.vertical, 26 * unit)
                .background { RoundedRectangle(cornerRadius: 30 * unit, style: .continuous).fill(.ultraThinMaterial).environment(\.colorScheme, .dark).overlay { RoundedRectangle(cornerRadius: 30 * unit, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: unit) }.opacity(isShown ? 1 : 0).animation(.smooth(duration: 1).delay(0.6), value: isShown) }
        } else { content }
    }
}

/// Fotoecke wie im Klebealbum.
private struct Corner: Shape {
    func path(in r: CGRect) -> Path { Path { p in p.addLines([CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY)]); p.closeSubpath() } }
}

/// Zahl, die hochzählt.
private struct CountUp: View, Animatable {
    var value: Double
    let isYear: Bool
    var animatableData: Double { get { value } set { value = newValue } }
    var body: some View { Text(isYear ? String(Int(value.rounded())) : Int(value.rounded()).formatted(.number.locale(Locale(identifier: "de_DE")))).monospacedDigit() }
}

/// Ein Bild steht groß im Licht, die anderen warten am Rand und kommen nacheinander dran.
private struct SpotlightStage: View {
    let slide: Slide
    let size: CGSize
    let settings: ShowSettings
    let isRunning: Bool
    @State private var i = 0

    var body: some View {
        let unit = sqrt(size.width * size.height) / 1440, isWide = size.width > size.height, side = 118 * unit
        ZStack {
            if !slide.items.isEmpty {
                big(slide.items[i % slide.items.count], unit).id(i).transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 1.06)), removal: .opacity))
            }
            let layout = isWide ? AnyLayout(VStackLayout(spacing: 16 * unit)) : AnyLayout(HStackLayout(spacing: 16 * unit))
            layout {
                ForEach(Array(slide.items.enumerated()), id: \.element.id) { k, item in
                    let isOn = k == i % slide.items.count
                    PhotoCell(item: item, size: CGSize(width: side, height: side), radius: 18 * unit, zoom: 1)
                        .overlay { RoundedRectangle(cornerRadius: 18 * unit, style: .continuous).strokeBorder(isOn ? Theme.gold : .white.opacity(0.5), lineWidth: (isOn ? 5 : 2) * unit) }
                        .shadow(color: .black.opacity(0.5), radius: 12 * unit, y: 6 * unit).scaleEffect(isOn ? 1.12 : 0.94).opacity(isOn ? 1 : 0.75)
                }
            }
            .padding(50 * unit).padding(.top, isWide ? 0 : 60 * unit)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isWide ? (settings.tvSide == .right ? .leading : .trailing) : .top)
        }
        .task(id: isRunning) {
            guard isRunning, slide.items.count > 1 else { return }
            let pause = max(2.2, settings.duration / Double(slide.items.count))
            while !Task.isCancelled, i < slide.items.count - 1 {
                try? await Task.sleep(for: .seconds(pause))
                if !Task.isCancelled { withAnimation(.smooth(duration: 1.3)) { i += 1 } }
            }
        }
    }

    @ViewBuilder private func big(_ item: SlideItem, _ unit: CGFloat) -> some View {
        let ratio = item.aspect / (size.width / size.height)
        if min(ratio, 1 / ratio) > 0.62, !item.isShrunk(in: size) { PhotoCell(item: item, size: size, radius: 0, zoom: 1) } else {
            let h = min(size.height * (size.width > size.height ? 0.9 : 0.66), size.width * 0.84 / item.aspect)
            PhotoCell(item: item, size: CGSize(width: h * item.aspect, height: h), radius: 26 * unit, zoom: 1).shadow(color: .black.opacity(0.5), radius: 50 * unit, y: 20 * unit)
        }
    }
}

/// Bewegt sich wirklich auf der Bahn und nicht geradlinig zwischen zwei Punkten.
private struct Orbit: ViewModifier, Animatable {
    var angle: Double
    let rx: CGFloat, ry: CGFloat
    var animatableData: Double { get { angle } set { angle = newValue } }
    func body(content: Content) -> some View { content.offset(x: cos(angle) * rx, y: sin(angle) * ry) }
}

private struct Slant: Shape {
    /// Ecken entlang der Laufrichtung: oben Anfang und Ende, unten Ende und Anfang.
    let a: CGFloat, b: CGFloat, c: CGFloat, d: CGFloat
    let isWide: Bool
    func path(in r: CGRect) -> Path {
        let cross = isWide ? r.height : r.width
        func point(_ along: CGFloat, _ across: CGFloat) -> CGPoint { isWide ? CGPoint(x: along, y: across) : CGPoint(x: across, y: along) }
        return Path { p in p.addLines([point(a, 0), point(b, 0), point(c, cross), point(d, cross)]); p.closeSubpath() }
    }
}

/// Ein Foto, das seine Zelle füllt und langsam auf das Gesicht zufährt.
struct PhotoCell: View {
    let item: SlideItem
    let size: CGSize
    let radius: CGFloat
    let zoom: CGFloat
    /// Was schräge Kanten von der Zelle verdecken.
    var inset = CGSize.zero

    var body: some View {
        let (frame, limit) = LayoutEngine.frame(aspect: item.aspect, cell: size, focus: item.focus, faces: item.faces, inset: inset)
        let anchor = item.focus.map { UnitPoint(x: $0.midX, y: $0.midY) } ?? .center
        let isSmaller = frame.width < size.width - 1 || frame.height < size.height - 1
        Color.clear
            .frame(width: max(0, size.width), height: max(0, size.height))
            .background {
                // Passt das Foto nur kleiner hinein, füllt es weichgezeichnet seinen eigenen Rand.
                if isSmaller { Image(uiImage: item.image).resizable().scaledToFill().frame(width: max(0, size.width), height: max(0, size.height)).blur(radius: min(size.width, size.height) * 0.06, opaque: true).overlay(.black.opacity(0.25)).clipped() }
            }
            .overlay(alignment: .topLeading) {
                Image(uiImage: item.image).resizable().interpolation(.high)
                    .frame(width: max(0, frame.width), height: max(0, frame.height))
                    .scaleEffect(min(zoom, limit), anchor: anchor)
                    .offset(x: frame.minX, y: frame.minY)
            }
            .clipShape(.rect(cornerRadius: radius, style: .continuous))
    }
}

/// Spielt nur den schönen Ausschnitt eines Videos.
private struct ClipPlayer: UIViewRepresentable {
    let clip: ClipPlayback
    let isMuted: Bool
    let isPaused: Bool

    final class PlayerSurface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    final class Loop { var token: NSObjectProtocol?; deinit { if let token { NotificationCenter.default.removeObserver(token) } } }
    func makeCoordinator() -> Loop { Loop() }

    func makeUIView(context: Context) -> PlayerSurface {
        let view = PlayerSurface(), item = AVPlayerItem(asset: clip.asset)
        item.forwardPlaybackEndTime = clip.range.end
        let player = AVPlayer(playerItem: item)
        player.isMuted = isMuted
        // Das Bild gehört auf unsere Bühne, nicht in den Vollbildmodus von AirPlay.
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = true
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
        player.seek(to: clip.range.start, toleranceBefore: .zero, toleranceAfter: .positiveInfinity)
        if clip.loops {
            context.coordinator.token = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak player] _ in player?.seek(to: .zero); player?.play() }
        }
        if !isPaused { player.play() }
        return view
    }

    func updateUIView(_ view: PlayerSurface, context: Context) {
        view.playerLayer.player?.isMuted = isMuted
        if isPaused { view.playerLayer.player?.pause() } else if let p = view.playerLayer.player, p.timeControlStatus == .paused, clip.loops || p.currentTime() < clip.range.end - CMTime(value: 1, timescale: 10) { p.play() }
    }

    static func dismantleUIView(_ view: PlayerSurface, coordinator: Loop) { view.playerLayer.player?.pause(); view.playerLayer.player = nil }
}

/// Realistischer Anflug auf den Ort, an dem die nächsten Fotos entstanden sind.
private struct PlaceFlight: View {
    let card: PlaceCard
    let size: CGSize
    let poster: UIImage?
    let isShown: Bool
    let isLive: Bool
    @State private var flying = false

    var body: some View {
        let unit = sqrt(size.width * size.height) / 1440, turn = Double(card.seed % 90) - 45
        ZStack {
            Color(red: 0.03, green: 0.05, blue: 0.1)
            if isShown {
                Map(initialPosition: .camera(MapCamera(centerCoordinate: card.coordinate, distance: 3_000_000)), interactionModes: [])
                    .mapStyle(.imagery(elevation: .realistic))
                    .mapControlVisibility(.hidden)
                    .mapCameraKeyframeAnimator(trigger: flying) { _ in
                        KeyframeTrack(\MapCamera.centerCoordinate) { LinearKeyframe(card.coordinate, duration: 10.2) }
                        KeyframeTrack(\MapCamera.distance) {
                            // Gleichmäßig abgestufte Höhen, sonst schwingt die Kurve bis unter die Dächer durch.
                            CubicKeyframe(2_496_000, duration: 0.8)
                            CubicKeyframe(1_515_000, duration: 0.8)
                            CubicKeyframe(726_000, duration: 0.8)
                            CubicKeyframe(297_000, duration: 0.8)
                            CubicKeyframe(112_300, duration: 0.8)
                            CubicKeyframe(42_500, duration: 0.8)
                            CubicKeyframe(17_400, duration: 0.8)
                            CubicKeyframe(8_330, duration: 0.8)
                            CubicKeyframe(5_050, duration: 0.8)
                            CubicKeyframe(4_200, duration: 0.8)
                            LinearKeyframe(4_000, duration: 2.2)
                        }
                        KeyframeTrack(\MapCamera.pitch) {
                            LinearKeyframe(0, duration: 2.6)
                            CubicKeyframe(58, duration: 4)
                            LinearKeyframe(62, duration: 3.6)
                        }
                        KeyframeTrack(\MapCamera.heading) {
                            LinearKeyframe(0, duration: 2)
                            CubicKeyframe(turn, duration: 4.6)
                            LinearKeyframe(turn + 24, duration: 3.6)
                        }
                    }
                    // Kartenrand mit Bedienelementen aus dem Bild schieben, die Quellenangabe bleibt sichtbar.
                    .allowsHitTesting(false)
            } else if let poster { Image(uiImage: poster).resizable().scaledToFill().frame(width: size.width, height: size.height).clipped() }
            LinearGradient(colors: [.black.opacity(0.35), .clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
            VStack(spacing: 12 * unit) {
                Image(systemName: "mappin.and.ellipse").font(.system(size: max(20, 44 * unit), weight: .light)).foregroundStyle(Theme.gold)
                Text(card.name).font(.system(size: max(28, 84 * unit), weight: .semibold, design: .serif)).multilineTextAlignment(.center).minimumScaleFactor(0.5)
                Text(card.date).font(.system(size: max(14, 30 * unit), weight: .medium)).opacity(0.85)
            }
            .foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 14 * unit)
            .padding(.horizontal, 60 * unit)
            .opacity(flying ? 1 : 0).offset(y: flying ? 0 : 30 * unit)
            .animation(.smooth(duration: 1.6).delay(1.4), value: flying)
            .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, (size.width > size.height ? 130 : 430) * unit)
        }
        .onAppear { if isLive { flying = true } }
        .onChange(of: isLive) { if isLive { flying = true } }
    }
}

/// Was der Fernseher zeigt.
struct TVRootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if model.viewer.isOpen {
                TVViewer(viewer: model.viewer).transition(.opacity)
            } else if model.show.isActive {
                StageView(show: model.show, role: .tv).transition(.opacity)
            } else { TVIdleView().transition(.opacity) }
        }
        .ignoresSafeArea()
        .animation(.smooth(duration: 1), value: model.show.isActive)
        .animation(.smooth(duration: 0.7), value: model.viewer.isOpen)
        .preferredColorScheme(.dark)
        .environment(\.locale, Locale(identifier: "de_DE"))
    }
}

/// Einzelnes Foto, Live-Foto oder Video, das jemand auf dem iPhone geöffnet hat, groß auf dem Fernseher.
struct TVViewer: View {
    let viewer: Viewer
    @State private var near = false
    var body: some View {
        GeometryReader { g in
            ZStack {
                AmbientBackground(isTV: true)
                if let b = viewer.backdrop { Image(uiImage: b).resizable().interpolation(.high).scaledToFill().frame(width: g.size.width, height: g.size.height).scaleEffect(near ? 1.2 : 1.05).clipped().transition(.opacity) }
                if let image = viewer.image {
                    let k = min(g.size.width / image.size.width, g.size.height / image.size.height), fills = max(g.size.width / image.size.width, g.size.height / image.size.height) / k < 1.12, s = fills ? 1 : 0.92
                    ZStack {
                        Image(uiImage: image).resizable().interpolation(.high)
                        if let p = viewer.player { FilmSurface(player: p).transition(.opacity) }
                    }
                    .frame(width: image.size.width * k * s, height: image.size.height * k * s)
                    .clipShape(.rect(cornerRadius: fills ? 0 : 22, style: .continuous))
                    .shadow(color: .black.opacity(0.55), radius: 50, y: 20)
                    .scaleEffect(viewer.player == nil && near ? 1.035 : 1)
                    .id(viewer.asset?.localIdentifier).transition(.opacity.combined(with: .scale(scale: 0.97)))
                }
                if let a = viewer.asset {
                    VStack(alignment: .leading, spacing: 4) {
                        if let l = a.location, let name = Places.shared.known(l.coordinate) { Text(name).font(.system(size: 40, weight: .semibold, design: .serif)) }
                        if let d = a.creationDate { Text(d.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Locale(identifier: "de_DE")))).font(.system(size: 26, weight: .medium)).opacity(0.85) }
                    }
                    .shadow(color: .black.opacity(0.8), radius: 10).padding(56).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            }
            .foregroundStyle(.white)
        }
        .onAppear { withAnimation(.easeInOut(duration: 16).repeatForever(autoreverses: true)) { near = true } }
    }
}

/// Ruhebild auf dem Fernseher: Uhr, eigene Lieblingsbilder und der Stand der Analyse.
struct TVIdleView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let settings = model.show.settings, isClock = settings.tvIdle == .clock, words = settings.tvMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        ZStack(alignment: isClock ? .center : .bottomLeading) {
            AmbientBackground(isTV: true)
            switch settings.tvIdle {
            case .photos: HeroCarousel(assets: model.discover.hero, pixel: 1920, isTV: true)
            case .wall: PhotoWall(assets: model.discover.hero)
            case .clock: AtmosphereView(kind: settings.tvAlways.first ?? .dust, seed: 5)
            }
            if !isClock { LinearGradient(colors: [.black.opacity(0.15), .clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom) }
            VStack(alignment: isClock ? .center : .leading, spacing: 14) {
                TimelineView(.everyMinute) { t in
                    VStack(alignment: isClock ? .center : .leading, spacing: 8) {
                        Text(t.date, format: .dateTime.hour().minute()).font(.system(size: isClock ? 300 : 130, weight: isClock ? .thin : .light, design: settings.tvFont.design)).monospacedDigit()
                        Text(t.date, format: .dateTime.weekday(.wide).day().month(.wide)).font(.system(size: isClock ? 48 : 34, weight: .medium)).opacity(0.9)
                    }
                }
                Text(words.isEmpty ? "Schöne Momente" : words).font(settings.tvFont.heading(54)).foregroundStyle(Theme.gold).lineLimit(2).minimumScaleFactor(0.5).padding(.top, isClock ? 30 : 0)
                Text("Wähle auf deinem iPhone, wen du sehen möchtest.").font(.system(size: 28)).opacity(0.8)
                if model.index.isWorking, model.index.total > 0 {
                    ProgressView(value: model.index.fraction) { Text("Fotos werden entdeckt: \(model.index.done.formatted()) von \(model.index.total.formatted())").font(.system(size: 22)) }
                        .tint(Theme.gold).frame(width: 620).padding(.top, 16)
                }
            }
            .foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 12).padding(80)
            if settings.tvBrightness < 1 { Color.black.opacity(1 - settings.tvBrightness) }
        }
    }
}

/// Lieblingsbilder nebeneinander, von denen immer wieder eines wechselt.
private struct PhotoWall: View {
    let assets: [PHAsset]
    @State private var shown: [Int] = Array(0..<8)
    var body: some View {
        GeometryReader { g in
            let columns = 4, w = g.size.width / CGFloat(columns), h = g.size.height / 2
            if !assets.isEmpty {
                ZStack(alignment: .topLeading) {
                    ForEach(0..<8, id: \.self) { k in
                        AssetImage(asset: assets[shown[k] % assets.count], pixel: 900).id(shown[k]).transition(.opacity)
                            .frame(width: w - 8, height: h - 8).clipShape(.rect(cornerRadius: 14, style: .continuous)).offset(x: CGFloat(k % columns) * w + 4, y: CGFloat(k / columns) * h + 4)
                    }
                }
            }
        }
        .task(id: assets.count) {
            guard assets.count > 8 else { return }
            var next = 8, place = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
                withAnimation(.smooth(duration: 1.6)) { shown[place] = next }
                next = (next + 1) % assets.count
                while shown.contains(where: { $0 % assets.count == next }) { next = (next + 1) % assets.count }
                place = (place + 3) % 8
            }
        }
    }
}

/// Farbverlauf hinter allem. Auf dem Gerät bewegt er sich nur bei „Volle Pracht“, denn jede Bewegung
/// zwingt iOS, auch das Glas darüber ständig neu zu berechnen.
struct AmbientBackground: View {
    var isTV = false
    var body: some View {
        let motion = Look.shared.motion
        TimelineView(.animation(minimumInterval: 1 / 15, paused: !(motion == .full || isTV && motion == .balanced) || ShowEngine.isStrained)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let a = Float(sin(t * 0.21)) * 0.12, b = Float(cos(t * 0.17)) * 0.12
            let c = Theme.night
            MeshGradient(width: 3, height: 3,
                         points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5 + b], [0.5 + a, 0.45 + b], [1, 0.5 - a], [0, 1], [0.5, 1], [1, 1]],
                         colors: [c[0], c[3], c[0], c[1], c[2], c[1], c[3], c[1], c[3]])
        }
        .ignoresSafeArea()
    }
}
