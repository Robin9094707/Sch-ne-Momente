import AVFoundation
import MapKit
import SwiftUI

/// Die Leinwand – identisch auf iPhone, iPad und Fernseher, passt sich jeder Form an.
struct StageView: View {
    enum Role { case device, tv, preview }
    let show: ShowEngine
    var role = Role.device

    var body: some View {
        let settings = role == .tv ? tuned : show.live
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
            if settings.showClock, role != .preview, show.current != nil { ClockView(size: geo.size) }
            ReactionsView(reactions: show.reactions)
        }
        .clipped()
        .scaleEffect(role == .tv ? 1 - settings.tvMargin * 2 : 1)
        .background(.black)
        .ignoresSafeArea()
    }

    private var tuned: ShowSettings { var s = show.live; s.textSize = s.tvTextSize; return s }

    /// Die Vorschau auf dem iPhone baut nichts vorab auf, das schont den Akku.
    private var layers: [Slide] {
        var seen: Set<UUID> = []
        return (show.outgoing + [show.current, role == .preview ? nil : show.upcoming].compactMap { $0 }).filter { seen.insert($0.id).inserted }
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
                }
            case .place(let card): PlaceFlight(card: card, size: size, poster: slide.miniMap, isShown: !isPreview && !isStill, isLive: isLive)
            case .clip(let clip):
                backdrop
                clipStage(clip)
            case .title(let card): titleCard(card)
            case .quiz(let quiz):
                backdrop
                quizStage(quiz)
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
        case .place, .title, .quiz, .compare, .years: false
        case .clip: true
        case .photos(let s): ![.editorial, .postcard, .cinema].contains(s)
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
        let others = Array(slide.items.dropFirst()), short = min(size.width, size.height * (slide.showsInfo ? 0.86 : 1)), big = short * (isWide ? 0.44 : 0.52), small = short * (others.count > 5 ? 0.21 : 0.25)
        let rx = isWide ? size.width * 0.34 : size.width * 0.33, ry = isWide ? short * 0.33 : size.height * 0.27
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
        let step = min(isWide ? 0.24 : 0.34, 0.74 / Double(max(1, n - 1))), box = CGSize(width: size.width * step * 1.06, height: size.height * (isWide ? 0.56 : 0.4))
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
            infoText(large: false).frame(maxWidth: .infinity, alignment: .leading)
            mapBadge(isWide ? 190 * unit : 250 * unit)
        }
        .padding(.horizontal, 64 * unit)
        .padding(.bottom, isWide ? 54 * unit : 110 * unit)
        .padding(.top, 160 * unit)
        .frame(width: size.width, alignment: .leading)
        .background { LinearGradient(colors: [.clear, .black.opacity(0.35), .black.opacity(0.72)], startPoint: .top, endPoint: .bottom) }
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
        return VStack(alignment: .leading, spacing: 10 * unit) {
            if let caption = slide.caption {
                Text(caption.title).font(.system(size: font(large ? 66 : 60, 24), weight: .semibold, design: .serif))
                if !caption.text.isEmpty { Text(caption.text).font(.system(size: font(29, 15), design: .serif)).italic().opacity(0.92) }
                Text([slide.info.title, slide.info.subtitle].filter { !$0.isEmpty }.joined(separator: "  ·  "))
                    .font(.system(size: font(22, 12), weight: .medium)).opacity(0.75).padding(.top, 4 * unit)
            } else {
                Text(slide.info.title).font(.system(size: font(large ? 62 : 56, 24), weight: .semibold, design: .serif))
                if !slide.info.subtitle.isEmpty { Text(slide.info.subtitle).font(.system(size: font(26, 13), weight: .medium)).opacity(0.85) }
            }
            if let camera = slide.info.camera {
                Label(camera, systemImage: "camera").font(.system(size: font(18, 11), weight: .medium)).opacity(0.6).padding(.top, 2 * unit)
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.5), radius: 8 * unit, y: 2 * unit)
        .minimumScaleFactor(0.6)
        .contentTransition(.opacity)
        .opacity(shown ? 1 : 0)
        .offset(y: shown ? 0 : 24 * unit)
        .animation(.smooth(duration: 1.2).delay(0.8), value: arrived)
    }
}

/// Ein Foto, das seine Zelle füllt und langsam auf das Gesicht zufährt.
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
                AmbientBackground()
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
                AmbientBackground()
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
private struct TVIdleView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            AmbientBackground()
            HeroCarousel(assets: model.discover.hero, pixel: 1920)
            LinearGradient(colors: [.black.opacity(0.15), .clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 14) {
                TimelineView(.everyMinute) { t in Text(t.date, format: .dateTime.hour().minute()).font(.system(size: 130, weight: .light, design: .serif)) }
                Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide)).font(.system(size: 34, weight: .medium)).opacity(0.9)
                Text("Schöne Momente").font(.system(size: 54, weight: .semibold, design: .serif)).foregroundStyle(Theme.gold)
                Text("Wähle auf deinem iPhone, wen du sehen möchtest.").font(.system(size: 28)).opacity(0.8)
                if model.index.isWorking, model.index.total > 0 {
                    ProgressView(value: model.index.fraction) { Text("Fotos werden entdeckt: \(model.index.done.formatted()) von \(model.index.total.formatted())").font(.system(size: 22)) }
                        .tint(Theme.gold).frame(width: 620).padding(.top, 16)
                }
            }
            .foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 12).padding(80)
        }
    }
}

struct AmbientBackground: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { context in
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
