import SwiftUI

/// Die Leinwand – identisch auf iPhone, iPad und Fernseher, passt sich jeder Form an.
struct StageView: View {
    let show: ShowEngine

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if let slide = show.current {
                    SlideView(slide: slide, size: geo.size, duration: show.settings.duration)
                        .id(slide.id)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 1.05)), removal: .opacity))
                }
            }
        }
        .clipped()
        .ignoresSafeArea()
    }
}

struct SlideView: View {
    let slide: Slide
    let size: CGSize
    var duration = 12.0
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
            backdrop
            switch slide.style {
            case .hero: hero
            case .mosaic: mosaic
            case .prints: prints
            case .editorial: editorial
            }
            if slide.showsInfo, slide.style != .editorial { overlayInfo }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .onAppear {
            withAnimation(.smooth(duration: 1.3)) { arrived = true }
            withAnimation(.easeInOut(duration: duration + 4)) { drifting = true }
        }
    }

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
                PhotoCell(item: item, size: size, radius: 0, zoom: drifting ? 1.12 : 1)
            } else {
                // Hochformat auf dem Fernseher: ganz zeigen statt Köpfe abzuschneiden.
                let box = CGSize(width: size.width * (isWide ? 0.9 : 0.92), height: size.height * (isWide ? 0.9 : 0.8))
                let h = min(box.height, box.width / item.aspect), cell = CGSize(width: h * item.aspect, height: h)
                PhotoCell(item: item, size: cell, radius: 26 * unit, zoom: drifting ? 1.05 : 1)
                    .shadow(color: .black.opacity(0.5), radius: 50 * unit, y: 20 * unit)
                    .scaleEffect(drifting ? 1.02 : 0.98)
                    .offset(x: isWide && slide.showsInfo ? size.width * 0.14 : 0)
            }
        }
    }

    private var mosaic: some View {
        grid(in: size, gap: 14 * unit, margin: 14 * unit, radius: 20 * unit)
    }

    private func grid(in area: CGSize, gap: CGFloat, margin: CGFloat, radius: CGFloat) -> some View {
        let rects = slide.layout(in: area, gap: gap, margin: margin)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(slide.items.enumerated()), id: \.element.id) { i, item in
                let r = rects[i], fromLeft = r.midX < area.width / 2
                PhotoCell(item: item, size: r.size, radius: radius, zoom: drifting ? 1.09 : 1)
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

    private var prints: some View {
        let area = CGSize(width: size.width * 0.96, height: size.height * (slide.showsInfo ? 0.77 : 0.95))
        let rects = slide.layout(in: area, gap: 34 * unit, margin: 30 * unit)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(slide.items.enumerated()), id: \.element.id) { i, item in
                let r = rects[i], border = 14 * unit, foot = 34 * unit
                let h = min(r.height - border - foot, (r.width - border * 2) / item.aspect)
                let photo = CGSize(width: max(1, h * item.aspect), height: max(1, h))
                let tilt = Double((slide.seed >> UInt64(i * 5)) & 31) / 31 * 7 - 3.5
                PhotoCell(item: item, size: photo, radius: 3 * unit, zoom: drifting ? 1.05 : 1)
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
        .offset(y: slide.showsInfo ? -size.height * 0.105 : 0)
    }

    private var editorial: some View {
        let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        let photos = isWide ? CGSize(width: size.width * 0.66, height: size.height) : CGSize(width: size.width, height: size.height * 0.68)
        let words = isWide ? CGSize(width: size.width * 0.34, height: size.height) : CGSize(width: size.width, height: size.height * 0.32)
        return layout {
            if isWide { infoText(large: true).padding(56 * unit).frame(width: words.width, height: words.height, alignment: .leading) }
            grid(in: photos, gap: 12 * unit, margin: isWide ? 40 * unit : 18 * unit, radius: 14 * unit)
            if !isWide { infoText(large: true).padding(.horizontal, 44 * unit).frame(width: words.width, height: words.height, alignment: .topLeading) }
        }
    }

    // MARK: Text

    private var overlayInfo: some View {
        infoText(large: false)
            .padding(.horizontal, 64 * unit)
            .padding(.bottom, isWide ? 54 * unit : 110 * unit)
            .padding(.top, 160 * unit)
            .frame(width: size.width, alignment: .leading)
            .background {
                LinearGradient(colors: [.clear, .black.opacity(0.35), .black.opacity(0.72)], startPoint: .top, endPoint: .bottom)
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private func infoText(large: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10 * unit) {
            if let caption = slide.caption {
                Text(caption.title)
                    .font(.system(size: max(24, (large ? 66 : 60) * unit), weight: .semibold, design: .serif))
                if !caption.text.isEmpty {
                    Text(caption.text).font(.system(size: max(15, 29 * unit), design: .serif)).italic().opacity(0.92)
                }
                Text([slide.info.title, slide.info.subtitle].filter { !$0.isEmpty }.joined(separator: "  ·  "))
                    .font(.system(size: max(12, 22 * unit), weight: .medium)).opacity(0.75).padding(.top, 4 * unit)
            } else {
                Text(slide.info.title).font(.system(size: max(24, (large ? 62 : 56) * unit), weight: .semibold, design: .serif))
                if !slide.info.subtitle.isEmpty {
                    Text(slide.info.subtitle).font(.system(size: max(13, 26 * unit), weight: .medium)).opacity(0.85)
                }
            }
            if let camera = slide.info.camera {
                Label(camera, systemImage: "camera").font(.system(size: max(11, 18 * unit), weight: .medium)).opacity(0.6).padding(.top, 2 * unit)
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

/// Was der Fernseher zeigt.
struct TVRootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            AmbientBackground()
            if model.show.isActive {
                StageView(show: model.show).transition(.opacity)
                if model.show.current == nil { ProgressView().controlSize(.extraLarge).tint(.white) }
            } else {
                VStack(spacing: 18) {
                    Image(systemName: "sparkles.tv").font(.system(size: 80, weight: .light)).foregroundStyle(Theme.gold)
                    Text("Schöne Momente").font(.system(size: 72, weight: .semibold, design: .serif))
                    Text("Verbunden. Wähle auf deinem iPhone, wen du sehen möchtest.").font(.system(size: 28)).opacity(0.75)
                }
                .foregroundStyle(.white)
            }
        }
        .ignoresSafeArea()
        .animation(.smooth(duration: 1), value: model.show.isActive)
        .preferredColorScheme(.dark)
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
