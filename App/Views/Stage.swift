import AVFoundation
import MapKit
import SwiftUI

/// Die Leinwand – identisch auf iPhone, iPad und Fernseher, passt sich jeder Form an.
struct StageView: View {
    let show: ShowEngine
    /// Kleine Vorschau auf dem iPhone, während der Fernseher läuft: stumm und ohne zweite Karte.
    var isPreview = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                ForEach([show.outgoing, show.current].compactMap { $0 }) { slide in
                    StageLayer(kind: slide.transition) {
                        SlideView(slide: slide, size: geo.size, settings: show.settings, isPreview: isPreview, isPaused: show.isPaused || slide.id != show.current?.id)
                    }
                    .transition(.identity)
                    .zIndex(Double(slide.order))
                }
                if show.settings.showClock, !isPreview, show.current != nil { ClockView(size: geo.size).zIndex(.greatestFiniteMagnitude) }
            }
        }
        .clipped()
        .ignoresSafeArea()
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
                }
            case .place(let card): PlaceFlight(card: card, size: size, poster: slide.miniMap, isLive: !isPreview && !isStill)
            case .clip(let clip):
                backdrop
                clipStage(clip)
            }
            if let a = slide.atmosphere, !isPreview { AtmosphereView(kind: a, seed: slide.seed, isStill: isStill) }
            if slide.showsInfo, hasOverlay { overlayInfo }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .onAppear {
            withAnimation(.smooth(duration: 1.3)) { arrived = true }
            withAnimation(.easeInOut(duration: slide.duration(settings.duration) + 4)) { drifting = true }
        }
    }

    private var hasOverlay: Bool { if case .place = slide.content { false } else { slide.style != .editorial } }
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
            if keep > 0.62 {
                ZStack {
                    PhotoCell(item: item, size: size, radius: 0, zoom: drift(0.1))
                    // Tiefeneffekt: Das Motiv kommt etwas schneller näher als der Hintergrund.
                    if let cutout = slide.cutout {
                        PhotoCell(item: SlideItem(asset: item.asset, image: cutout, focus: item.focus), size: size, radius: 0, zoom: drift(0.15))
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
                    .opacity(shown ? 1 : 0)
                    .scaleEffect(shown ? 1 : 0.92)
                    .offset(x: shown ? 0 : (fromLeft ? -40 : 40) * unit, y: shown ? 0 : 50 * unit)
                    .animation(.smooth(duration: 1.3).delay(Double(i) * 0.14), value: arrived)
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
                    .rotationEffect(.degrees(shown ? tilt : tilt * 4))
                    .scaleEffect(shown ? 1 : 1.35)
                    .opacity(shown ? 1 : 0)
                    .animation(.spring(duration: 1.1, bounce: 0.22).delay(Double(i) * 0.24), value: arrived)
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
                                .frame(width: photo.width * 1.9, height: photo.height * 1.7).offset(y: -photo.height * 0.18).opacity(shown ? 1 : 0)
                        }
                        .opacity(shown ? 1 : 0)
                        .animation(.smooth(duration: 1.6).delay(0.3 + Double(i) * 0.45), value: arrived)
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

    @ViewBuilder private func clipStage(_ clip: ClipPlayback) -> some View {
        let ratio = clip.aspect / (size.width / size.height), fills = min(ratio, 1 / ratio) > 0.62
        let h = min(size.height * 0.92, size.width * 0.94 / max(clip.aspect, 0.1))
        let box = fills ? size : CGSize(width: h * clip.aspect, height: h)
        ClipPlayer(clip: clip, isMuted: isPreview || !settings.clipSound, isPaused: isPaused)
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
        func font(_ size: CGFloat, _ least: CGFloat) -> CGFloat { max(least, size * unit) * k }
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
struct PhotoCell: View {
    let item: SlideItem
    let size: CGSize
    let radius: CGFloat
    let zoom: CGFloat

    var body: some View {
        let frame = LayoutEngine.fill(aspect: item.aspect, cell: size, focus: item.focus)
        let anchor = item.focus.map { UnitPoint(x: $0.midX, y: $0.midY) } ?? .center
        Color.clear
            .frame(width: max(0, size.width), height: max(0, size.height))
            .overlay(alignment: .topLeading) {
                Image(uiImage: item.image).resizable().interpolation(.high)
                    .frame(width: max(0, frame.width), height: max(0, frame.height))
                    .scaleEffect(zoom, anchor: anchor)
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
        player.play()
        return view
    }

    func updateUIView(_ view: PlayerSurface, context: Context) {
        view.playerLayer.player?.isMuted = isMuted
        if isPaused { view.playerLayer.player?.pause() } else if view.playerLayer.player?.timeControlStatus == .paused { view.playerLayer.player?.play() }
    }

    static func dismantleUIView(_ view: PlayerSurface, coordinator: ()) { view.playerLayer.player?.pause(); view.playerLayer.player = nil }
}

/// Realistischer Anflug auf den Ort, an dem die nächsten Fotos entstanden sind.
private struct PlaceFlight: View {
    let card: PlaceCard
    let size: CGSize
    let poster: UIImage?
    let isLive: Bool
    @State private var flying = false

    var body: some View {
        let unit = sqrt(size.width * size.height) / 1440, turn = Double(card.seed % 90) - 45
        ZStack {
            Color(red: 0.03, green: 0.05, blue: 0.1)
            if isLive {
                Map(initialPosition: .camera(MapCamera(centerCoordinate: card.coordinate, distance: 3_000_000)), interactionModes: [])
                    .mapStyle(.imagery(elevation: .realistic))
                    .mapControlVisibility(.hidden)
                    .mapCameraKeyframeAnimator(trigger: flying) { _ in
                        KeyframeTrack(\MapCamera.centerCoordinate) { LinearKeyframe(card.coordinate, duration: 10.2) }
                        KeyframeTrack(\MapCamera.distance) {
                            CubicKeyframe(1_200_000, duration: 1.6)
                            CubicKeyframe(90_000, duration: 2.6)
                            CubicKeyframe(6_500, duration: 2.6)
                            CubicKeyframe(4_200, duration: 3.4)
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
        .onAppear { flying = true }
    }
}

/// Was der Fernseher zeigt.
struct TVRootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if model.show.isActive {
                AmbientBackground()
                StageView(show: model.show).transition(.opacity)
                if model.show.current == nil { ProgressView().controlSize(.extraLarge).tint(.white) }
            } else { TVIdleView().transition(.opacity) }
        }
        .ignoresSafeArea()
        .animation(.smooth(duration: 1), value: model.show.isActive)
        .preferredColorScheme(.dark)
        .environment(\.locale, Locale(identifier: "de_DE"))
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
                Text("Schöne Momente").font(.system(size: 54, weight: .semibold, design: .serif))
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
