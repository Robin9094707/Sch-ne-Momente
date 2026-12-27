import SwiftUI

/// Eine Folie auf der Bühne. Sie entsteht fertig unter der laufenden, blendet sich dann genau einmal
/// ein und bleibt liegen, bis die nächste sie verdeckt hat – dazwischen ist nie Schwarz zu sehen.
struct StageLayer<Content: View>: View {
    let kind: SlideTransition
    /// `false`, solange die Folie verdeckt vorgeladen wird.
    let isLive: Bool
    @ViewBuilder let content: Content
    @State private var p: CGFloat = 0

    var body: some View {
        content.modifier(Reveal(p: isLive ? p : 1, kind: kind))
            .onAppear { if isLive { reveal() } }
            .onChange(of: isLive) { if isLive { reveal() } }
    }

    private func reveal() { withAnimation(.smooth(duration: kind.duration)) { p = 1 } }
}

struct Reveal: ViewModifier, Animatable {
    var p: CGFloat
    let kind: SlideTransition
    var animatableData: CGFloat { get { p } set { p = newValue } }

    func body(content: Content) -> some View {
        let q = 1 - p
        switch kind {
        case .fade: content.opacity(p)
        case .zoom: content.scaleEffect(1 + q * 0.35).opacity(p)
        case .blur: content.blur(radius: q * 26).scaleEffect(1 + q * 0.06).opacity(p)
        case .light: content.overlay { Color(red: 1, green: 0.95, blue: 0.85).opacity(sin(CGFloat.pi * min(max(p, 0), 1)) * 0.75) }.opacity(min(1, p * 2))
        case .slide: content.visualEffect { v, g in v.offset(x: g.size.width * q) }.shadow(color: .black.opacity(0.5 * q), radius: 40)
        case .drop: content.rotationEffect(.degrees(q * 5)).visualEffect { v, g in v.offset(y: -g.size.height * 1.15 * q) }.shadow(color: .black.opacity(0.5 * q), radius: 40)
        case .flip: content.rotation3DEffect(.degrees(q * 88), axis: (0, 1, 0), anchor: .leading, perspective: 0.45).opacity(min(1, p * 4))
        case .iris: content.mask { GeometryReader { g in let d = hypot(g.size.width, g.size.height) * 1.02 * p; Circle().frame(width: d, height: d).position(x: g.size.width / 2, y: g.size.height / 2) } }
        case .wipe:
            content.mask {
                LinearGradient(stops: [.init(color: .black, location: p * 1.4 - 0.4), .init(color: .clear, location: p * 1.4)], startPoint: .leading, endPoint: .trailing)
            }
        case .heart: content.mask { GeometryReader { g in Image(systemName: "heart.fill").resizable().frame(width: hypot(g.size.width, g.size.height) * 2.7 * p * p, height: hypot(g.size.width, g.size.height) * 2.5 * p * p).position(x: g.size.width / 2, y: g.size.height / 2) } }
        case .curtain:
            // Öffnet sich breit und weich, damit nie ein schmaler Streifen in der Mitte steht.
            let open = p * 0.56
            content.mask { LinearGradient(stops: [.init(color: .clear, location: 0.5 - open - 0.3), .init(color: .black, location: 0.5 - open), .init(color: .black, location: 0.5 + open), .init(color: .clear, location: 0.5 + open + 0.3)], startPoint: .leading, endPoint: .trailing) }
                .opacity(min(1, p * 2.5))
        case .clock:
            content.mask { GeometryReader { g in Pie(p: p).frame(width: hypot(g.size.width, g.size.height) * 1.1, height: hypot(g.size.width, g.size.height) * 1.1).position(x: g.size.width / 2, y: g.size.height / 2) } }
        case .diagonal:
            content.mask { LinearGradient(stops: [.init(color: .black, location: p * 1.35 - 0.35), .init(color: .clear, location: p * 1.35)], startPoint: .topLeading, endPoint: .bottomTrailing) }
        case .stripes:
            content.mask {
                Canvas { c, size in
                    let n = 14, w = size.width / CGFloat(n)
                    for i in 0..<n { let t = min(1, max(0, p * 1.7 - CGFloat((i * 5) % n) / CGFloat(n) * 0.7)); c.fill(Path(CGRect(x: CGFloat(i) * w - 0.5, y: 0, width: w + 1, height: size.height)), with: .color(.black.opacity(t))) }
                }
            }
        case .bubbles:
            content.mask {
                Canvas { c, size in
                    let nx = size.width > size.height ? 9 : 5, ny = size.width > size.height ? 5 : 10, w = size.width / CGFloat(nx), h = size.height / CGFloat(ny), full = hypot(w, h) * 0.56
                    for x in 0..<nx { for y in 0..<ny {
                        let wait = Double((x * 5 + y * 7) % 13) / 13 * 0.55, t = min(1, max(0, (p - wait) / 0.45)), r = full * t
                        c.fill(Path(ellipseIn: CGRect(x: (CGFloat(x) + 0.5) * w - r, y: (CGFloat(y) + 0.5) * h - r, width: r * 2, height: r * 2)), with: .color(.black))
                    } }
                }
            }
        case .star: content.mask { GeometryReader { g in Image(systemName: "star.fill").resizable().rotationEffect(.degrees(q * 70)).frame(width: hypot(g.size.width, g.size.height) * 3.2 * p * p, height: hypot(g.size.width, g.size.height) * 3.2 * p * p).position(x: g.size.width / 2, y: g.size.height / 2) } }
        case .tilt: content.rotation3DEffect(.degrees(q * 80), axis: (1, 0, 0), anchor: .bottom, perspective: 0.4).opacity(min(1, p * 3))
        case .swing: content.rotationEffect(.degrees(q * -14), anchor: .top).scaleEffect(1 + q * 0.3).opacity(min(1, p * 2.2))
        case .rise: content.scaleEffect(1 - q * 0.08).visualEffect { v, g in v.offset(y: g.size.height * q) }.shadow(color: .black.opacity(0.5 * q), radius: 40)
        case .prism: content.hueRotation(.degrees(q * 150)).saturation(1 + q * 1.2).blur(radius: q * 14).scaleEffect(1 + q * 0.12).opacity(min(1, p * 1.8))
        case .focus: content.blur(radius: q * 40).scaleEffect(1 + q * 0.4).opacity(min(1, p * 1.7))
        case .flash:
            // Der Wechsel geschieht im hellsten Augenblick, davor bleibt das alte Bild sichtbar.
            content.opacity(p < 0.35 ? 0 : 1).overlay { Color(red: 1, green: 0.98, blue: 0.94).opacity(p < 0.35 ? max(0, p) / 0.35 : max(0, 1 - p) / 0.65) }
        case .honeycomb, .brush, .ink, .shutter, .snowfall, .burst, .spiral, .wave, .clouds, .ripple, .blossom, .keys:
            content.mask { Canvas { c, size in PaintedMask.draw(kind, &c, size, p) } }
        case .tiles:
            content.mask {
                Canvas { c, size in
                    let nx = size.width > size.height ? 8 : 5, ny = size.width > size.height ? 5 : 9
                    for x in 0..<nx { for y in 0..<ny {
                        let wait = Double((x * 7 + y * 13) % 11) / 11 * 0.6, t = min(1, max(0, (p - wait) / 0.4))
                        let w = size.width / CGFloat(nx), h = size.height / CGFloat(ny)
                        c.fill(Path(CGRect(x: (CGFloat(x) + 0.5) * w - (w + 1) * t / 2, y: (CGFloat(y) + 0.5) * h - (h + 1) * t / 2, width: (w + 1) * t, height: (h + 1) * t)), with: .color(.black))
                    } }
                }
            }
        case .blinds:
            content.mask {
                GeometryReader { g in
                    let w = g.size.width / 9
                    HStack(spacing: 0) { ForEach(0..<9, id: \.self) { i in Rectangle().frame(width: (w + 1) * min(1, max(0, p * 1.6 - CGFloat(i) * 0.075))).frame(width: w, alignment: .leading) } }
                }
            }
        }
    }
}

/// Gemalte Übergänge. Bei `p` = 1 ist jede Fläche vollständig gedeckt.
private enum PaintedMask {
    static func draw(_ kind: SlideTransition, _ c: inout GraphicsContext, _ size: CGSize, _ p: CGFloat) {
        let p = min(1, max(0, p)), w = size.width, h = size.height, diagonal = hypot(w, h), middle = CGPoint(x: w / 2, y: h / 2)
        if p >= 0.9985 { c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black)); return }
        /// Fortschritt eines Teils, der erst nach `wait` beginnt und dann `length` lang braucht.
        func part(_ wait: CGFloat, _ length: CGFloat) -> CGFloat { min(1, max(0, (p - wait) / length)) }
        func noise(_ i: Int) -> CGFloat { let x = sin(Double(i) * 127.1) * 43758.5453; return CGFloat(x - x.rounded(.down)) }
        var shape = Path()
        switch kind {
        case .honeycomb:
            let r = diagonal / 15, dx = r * 1.5, dy = r * sqrt(3)
            for x in 0...Int(w / dx + 1) { for y in 0...Int(h / dy + 1) {
                let m = CGPoint(x: CGFloat(x) * dx, y: (CGFloat(y) + (x % 2 == 0 ? 0 : 0.5)) * dy), t = part(hypot(m.x - middle.x, m.y - middle.y) / diagonal * 1.05, 0.4)
                if t > 0 { shape.addPath(polygon(6, m, r * 1.06 * t, turn: 0)) }
            } }
        case .brush:
            let n = 7, band = h / CGFloat(n)
            for i in 0..<n {
                let t = part(CGFloat((i * 3) % n) * 0.085, 0.45), length = (w + band * 2.4) * t, y = band * CGFloat(i) - band * 0.08
                if t > 0 { shape.addPath(Path(roundedRect: CGRect(x: i % 2 == 0 ? -band * 1.2 : w + band * 1.2 - length, y: y, width: length, height: band * 1.16), cornerRadius: band * 0.58 * (1 - t * t))) }
            }
        case .ink:
            for i in 0..<14 {
                let t = part(noise(i) * 0.4, 0.58), r = diagonal * (0.16 + noise(i + 40) * 0.12) * pow(t, 0.7), m = CGPoint(x: noise(i + 20) * w, y: noise(i + 60) * h)
                shape.addEllipse(in: CGRect(x: m.x - r, y: m.y - r * 0.92, width: r * 2, height: r * 1.84))
            }
            let r = diagonal * 0.52 * pow(part(0.3, 0.68), 1.4); shape.addEllipse(in: CGRect(x: middle.x - r, y: middle.y - r, width: r * 2, height: r * 2))
        case .ripple:
            // Ringe breiten sich wie im Wasser aus und wachsen dann zusammen.
            let n = 9, ring = diagonal * 0.52 / CGFloat(n)
            for i in 0..<n {
                let t = part(CGFloat(i) / CGFloat(n) * 0.6, 0.38)
                if t > 0 { let r = ring * (CGFloat(i) + t / 2); shape.addPath(Path(ellipseIn: CGRect(x: middle.x - r, y: middle.y - r, width: r * 2, height: r * 2)).strokedPath(StrokeStyle(lineWidth: ring * t * 1.06))) }
            }
        case .blossom:
            let long = diagonal * 0.75 * pow(part(0, 0.7), 1.3), wide = long * 0.42
            for i in 0..<8 where long > 0 {
                shape.addPath(Path(ellipseIn: CGRect(x: 0, y: -wide / 2, width: long, height: wide)), transform: CGAffineTransform(translationX: middle.x, y: middle.y).rotated(by: CGFloat(i) * .pi / 4 + p * 0.8))
            }
            let r = diagonal * 0.52 * pow(part(0.25, 0.72), 1.5); shape.addEllipse(in: CGRect(x: middle.x - r, y: middle.y - r, width: r * 2, height: r * 2))
        case .keys:
            let n = w > h ? 18 : 10, key = w / CGFloat(n)
            for i in 0..<n {
                let t = part(CGFloat((i * 7) % n) / CGFloat(n) * 0.5, 0.45), length = h * 1.01 * t
                if t > 0 { shape.addRect(CGRect(x: CGFloat(i) * key - 0.5, y: i % 2 == 0 ? 0 : h - length, width: key + 1, height: length)) }
            }
        case .shutter: shape = polygon(7, middle, diagonal * 0.6 * p, turn: p * 1.6)
        case .snowfall:
            let nx = w > h ? 14 : 8, ny = w > h ? 8 : 15, cw = w / CGFloat(nx), ch = h / CGFloat(ny), full = hypot(cw, ch) * 0.6
            for x in 0..<nx { for y in 0..<ny {
                let k = noise(x * 31 + y * 7), r = full * part(CGFloat(y) / CGFloat(ny) * 0.4 + k * 0.2, 0.38)
                shape.addEllipse(in: CGRect(x: (CGFloat(x) + 0.5) * cw - r, y: (CGFloat(y) + 0.5) * ch - r, width: r * 2, height: r * 2))
            } }
        case .burst:
            let n = 16, step = 2 * CGFloat.pi / CGFloat(n), open = step * min(1, p * 1.05) * 1.02
            for i in 0..<n {
                let a = CGFloat(i) * step + p * 0.5
                shape.move(to: middle); shape.addLine(to: CGPoint(x: middle.x + cos(a - open / 2) * diagonal, y: middle.y + sin(a - open / 2) * diagonal))
                shape.addLine(to: CGPoint(x: middle.x + cos(a + open / 2) * diagonal, y: middle.y + sin(a + open / 2) * diagonal)); shape.closeSubpath()
            }
        case .spiral:
            let nx = w > h ? 16 : 9, ny = w > h ? 9 : 18, cw = w / CGFloat(nx), ch = h / CGFloat(ny)
            for x in 0..<nx { for y in 0..<ny {
                let m = CGPoint(x: (CGFloat(x) + 0.5) * cw, y: (CGFloat(y) + 0.5) * ch), turn = (atan2(m.y - middle.y, m.x - middle.x) / .pi + 1) / 2, far = hypot(m.x - middle.x, m.y - middle.y) / diagonal * 2
                let t = part((turn * 0.35 + far * 0.65) * 0.66, 0.32)
                if t > 0 { shape.addRect(CGRect(x: m.x - (cw + 1.5) * t / 2, y: m.y - (ch + 1.5) * t / 2, width: (cw + 1.5) * t, height: (ch + 1.5) * t)) }
            } }
        case .wave:
            func top(_ x: CGFloat) -> CGFloat { h * (1.06 - p * 1.2) + sin(x / w * 7 + p * 5) * h * 0.05 }
            shape.move(to: CGPoint(x: 0, y: h))
            for x in stride(from: CGFloat(0), through: w + w / 48, by: w / 48) { shape.addLine(to: CGPoint(x: x, y: top(x))) }
            shape.addLine(to: CGPoint(x: w + w / 48, y: h)); shape.closeSubpath()
        case .clouds:
            let nx = w > h ? 6 : 4, ny = w > h ? 4 : 7, cw = w / CGFloat(nx), ch = h / CGFloat(ny), full = hypot(cw, ch) * 0.58 / 0.5
            for x in 0..<nx { for y in 0..<ny {
                let r = full * part(noise(x * 13 + y * 5) * 0.45, 0.54), m = CGPoint(x: (CGFloat(x) + 0.5) * cw, y: (CGFloat(y) + 0.5) * ch)
                if r > 0 { c.fill(Path(ellipseIn: CGRect(x: m.x - r, y: m.y - r, width: r * 2, height: r * 2)), with: .radialGradient(Gradient(stops: [.init(color: .black, location: 0.5), .init(color: .clear, location: 1)]), center: m, startRadius: 0, endRadius: r)) }
            } }
        default: break
        }
        c.fill(shape, with: .color(.black))
    }

    private static func polygon(_ n: Int, _ m: CGPoint, _ r: CGFloat, turn: CGFloat) -> Path {
        Path { path in
            path.addLines((0..<n).map { i in let a = CGFloat(i) / CGFloat(n) * 2 * .pi + turn; return CGPoint(x: m.x + cos(a) * r, y: m.y + sin(a) * r) })
            path.closeSubpath()
        }
    }
}

/// Tortenstück, das sich wie ein Uhrzeiger zum vollen Kreis öffnet.
private struct Pie: Shape {
    var p: CGFloat
    func path(in r: CGRect) -> Path {
        if p >= 0.9985 { return Path(r) }
        return Path { path in path.move(to: CGPoint(x: r.midX, y: r.midY)); path.addArc(center: CGPoint(x: r.midX, y: r.midY), radius: r.width / 2, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * Double(max(0.0001, p))), clockwise: false); path.closeSubpath() }
    }
}

/// Bewegte Lichter, Goldstaub, Schnee oder Filmkorn über dem Bild.
struct AtmosphereView: View {
    let kind: Atmosphere
    let seed: UInt64
    var isStill = false

    private static let noise: Image = {
        let n = 256
        var random = SeededRandom(3)
        let bytes = (0..<n * n).map { _ in UInt8.random(in: 0...255, using: &random) }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let cg = CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        return Image(decorative: cg, scale: 1)
    }()

    private func value(_ i: Int, _ k: Int) -> Double {
        let x = sin(Double(i) * 12.9898 + Double(k) * 78.233 + Double(seed % 997)) * 43758.5453
        return x - x.rounded(.down)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: kind == .grain ? 1 / 12 : 1 / 30, paused: isStill)) { time in
            let t = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000)
            Canvas { c, size in draw(&c, size, t) }
        }
        .blendMode(kind == .grain ? .overlay : kind.isSolid ? .normal : .plusLighter)
        .opacity(kind == .grain ? 0.16 : 1)
        .allowsHitTesting(false)
    }

    private func draw(_ c: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let unit = sqrt(size.width * size.height) / 1440
        func dot(_ x: Double, _ y: Double, _ r: Double, _ color: Color) {
            let box = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
            c.fill(Path(ellipseIn: box), with: .radialGradient(Gradient(colors: [color, color.opacity(0)]), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
        }
        switch kind {
        case .grain:
            let step = Int(t * 12)
            c.fill(Path(CGRect(origin: .zero, size: size)), with: .tiledImage(Self.noise, origin: CGPoint(x: value(step, 1) * 256, y: value(step, 2) * 256), scale: max(1, unit * 1.6)))
        case .dust:
            for i in 0..<34 {
                let y = (value(i, 1) - t * (0.006 + value(i, 2) * 0.012)).truncatingRemainder(dividingBy: 1), x = value(i, 3) + sin(t * 0.25 + Double(i)) * 0.02
                let glow = 0.25 + 0.35 * sin(t * (0.5 + value(i, 4)) + Double(i))
                dot(x * size.width, (y < 0 ? y + 1 : y) * size.height, (3 + value(i, 5) * 9) * unit, Color(red: 1, green: 0.86, blue: 0.6).opacity(max(0, glow)))
            }
        case .snow:
            for i in 0..<60 {
                let y = (value(i, 1) + t * (0.03 + value(i, 2) * 0.05)).truncatingRemainder(dividingBy: 1), x = value(i, 3) + sin(t * 0.5 + Double(i)) * 0.015
                dot(x * size.width, y * size.height, (4 + value(i, 5) * 9) * unit, .white.opacity(0.3 + value(i, 6) * 0.45))
            }
        case .petals, .confetti:
            let party = kind == .confetti, n = party ? 46 : 22
            for i in 0..<n {
                let y = (value(i, 1) + t * (party ? 0.07 : 0.028) * (0.7 + value(i, 2))).truncatingRemainder(dividingBy: 1.15) - 0.08, x = value(i, 3) + sin(t * (0.5 + value(i, 4)) + Double(i)) * 0.03
                let w = (party ? 11 : 20) * unit * (0.7 + value(i, 5) * 0.8), h = w * (party ? 1.7 : 0.62) * (0.35 + 0.65 * abs(sin(t * (1 + value(i, 6)) + Double(i))))
                let color = party ? [Color(red: 1, green: 0.8, blue: 0.35), Color(red: 0.98, green: 0.45, blue: 0.5), Color(red: 0.45, green: 0.75, blue: 0.95), .white][i % 4] : [Color(red: 1, green: 0.78, blue: 0.84), Color(red: 1, green: 0.9, blue: 0.92)][i % 2]
                var piece = c
                piece.translateBy(x: x * size.width, y: y * size.height); piece.rotate(by: .radians(t * (0.4 + value(i, 7)) + Double(i)))
                piece.fill(party ? Path(CGRect(x: -w / 2, y: -h / 2, width: w, height: h)) : Path(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h)), with: .color(color.opacity(0.8)))
            }
        case .rain:
            for i in 0..<90 {
                let speed = 0.9 + value(i, 2) * 0.7, y = (value(i, 1) + t * speed).truncatingRemainder(dividingBy: 1.1) - 0.05, x = value(i, 3) * 1.1 - y * 0.05, length = (26 + value(i, 4) * 34) * unit
                var drop = Path(); drop.move(to: CGPoint(x: x * size.width, y: y * size.height)); drop.addLine(to: CGPoint(x: x * size.width - length * 0.09, y: y * size.height + length))
                c.stroke(drop, with: .color(Color(red: 0.75, green: 0.85, blue: 1).opacity(0.12 + value(i, 5) * 0.22)), style: StrokeStyle(lineWidth: (1 + value(i, 6) * 1.6) * unit, lineCap: .round))
            }
        case .stars:
            for i in 0..<44 { dot(value(i, 1) * size.width, value(i, 2) * size.height * 0.75, (3 + value(i, 3) * 5) * unit, .white.opacity(max(0, 0.35 + 0.45 * sin(t * (0.5 + value(i, 4)) + Double(i) * 2)))) }
            // Alle paar Sekunden zieht eine Sternschnuppe vorüber.
            for lane in 0..<2 {
                let length = 5.5 + Double(lane) * 3.1, turn = Int(t / length), life = (t / length - Double(turn)) * length / 1.1
                guard life < 1 else { continue }
                let from = CGPoint(x: (0.1 + value(turn, 11 + lane) * 0.7) * size.width, y: value(turn, 14 + lane) * 0.35 * size.height), run = size.width * 0.34, head = CGPoint(x: from.x + run * life, y: from.y + run * 0.42 * life), tail = CGPoint(x: head.x - run * 0.3 * min(1, life * 3), y: head.y - run * 0.126 * min(1, life * 3))
                var line = Path(); line.move(to: tail); line.addLine(to: head)
                c.stroke(line, with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(0.9 * (1 - life))]), startPoint: tail, endPoint: head), style: StrokeStyle(lineWidth: 4 * unit, lineCap: .round))
                dot(head.x, head.y, 12 * unit, .white.opacity(1 - life))
            }
        case .bubbles:
            for i in 0..<18 {
                let y = 1.1 - (value(i, 1) + t * (0.025 + value(i, 2) * 0.03)).truncatingRemainder(dividingBy: 1.2), x = value(i, 3) + sin(t * 0.4 + Double(i)) * 0.03, r = (16 + value(i, 4) * 46) * unit
                let box = CGRect(x: x * size.width - r, y: y * size.height - r, width: r * 2, height: r * 2), tint = [Color(red: 0.7, green: 0.9, blue: 1), Color(red: 1, green: 0.8, blue: 0.95), Color(red: 0.85, green: 1, blue: 0.85)][i % 3]
                c.fill(Path(ellipseIn: box), with: .radialGradient(Gradient(stops: [.init(color: .clear, location: 0.6), .init(color: tint.opacity(0.32), location: 1)]), center: CGPoint(x: box.midX, y: box.midY), startRadius: 0, endRadius: r))
                dot(box.midX - r * 0.36, box.midY - r * 0.4, r * 0.24, .white.opacity(0.65))
            }
        case .leaves:
            for i in 0..<20 {
                let y = (value(i, 1) + t * 0.035 * (0.7 + value(i, 2))).truncatingRemainder(dividingBy: 1.15) - 0.08, x = value(i, 3) + sin(t * (0.6 + value(i, 4)) + Double(i)) * 0.05, w = 26 * unit * (0.7 + value(i, 5) * 0.9), h = w * 0.5 * (0.4 + 0.6 * abs(cos(t * (0.8 + value(i, 6)) + Double(i))))
                var leaf = c; leaf.translateBy(x: x * size.width, y: y * size.height); leaf.rotate(by: .radians(sin(t * 0.9 + Double(i)) * 1.2 + Double(i)))
                var shape = Path(); shape.move(to: CGPoint(x: -w / 2, y: 0)); shape.addQuadCurve(to: CGPoint(x: w / 2, y: 0), control: CGPoint(x: 0, y: -h)); shape.addQuadCurve(to: CGPoint(x: -w / 2, y: 0), control: CGPoint(x: 0, y: h))
                leaf.fill(shape, with: .color([Color(red: 0.86, green: 0.45, blue: 0.13), Color(red: 0.93, green: 0.68, blue: 0.2), Color(red: 0.7, green: 0.24, blue: 0.13)][i % 3].opacity(0.85)))
            }
        case .hearts:
            for i in 0..<16 {
                let y = 1.08 - (value(i, 1) + t * (0.03 + value(i, 2) * 0.03)).truncatingRemainder(dividingBy: 1.16), x = value(i, 3) + sin(t * 0.7 + Double(i)) * 0.025, s = (16 + value(i, 4) * 26) * unit
                var heart = c; heart.translateBy(x: x * size.width, y: y * size.height); heart.rotate(by: .radians(sin(t + Double(i)) * 0.25))
                var shape = Path(); shape.move(to: CGPoint(x: 0, y: s * 0.9)); shape.addCurve(to: CGPoint(x: 0, y: -s * 0.35), control1: CGPoint(x: -s * 1.5, y: 0), control2: CGPoint(x: -s * 0.7, y: -s * 1.15)); shape.addCurve(to: CGPoint(x: 0, y: s * 0.9), control1: CGPoint(x: s * 0.7, y: -s * 1.15), control2: CGPoint(x: s * 1.5, y: 0))
                heart.fill(shape, with: .color(Color(red: 1, green: 0.42 + value(i, 5) * 0.3, blue: 0.55 + value(i, 5) * 0.2).opacity(0.3 + value(i, 6) * 0.35)))
            }
        case .aurora:
            for i in 0..<7 {
                let x = (Double(i) + 0.5) / 7 + sin(t * 0.09 + Double(i) * 1.7) * 0.07, color = [Color(red: 0.25, green: 1, blue: 0.65), Color(red: 0.2, green: 0.8, blue: 0.95), Color(red: 0.6, green: 0.4, blue: 1)][i % 3], reach = size.height * (0.5 + 0.14 * sin(t * 0.17 + Double(i)))
                var veil = c; veil.translateBy(x: x * size.width, y: 0); veil.scaleBy(x: 0.42, y: 1)
                veil.fill(Path(ellipseIn: CGRect(x: -reach, y: -reach, width: reach * 2, height: reach * 2)), with: .radialGradient(Gradient(colors: [color.opacity(0.2 + 0.08 * sin(t * 0.4 + Double(i) * 2)), color.opacity(0)]), center: .zero, startRadius: 0, endRadius: reach))
            }
        case .sparks:
            for i in 0..<40 {
                let life = (value(i, 1) + t * (0.06 + value(i, 2) * 0.09)).truncatingRemainder(dividingBy: 1), x = value(i, 3) + sin(t * (1 + value(i, 4)) + Double(i)) * 0.018 * (1 + life)
                dot(x * size.width, (1.03 - life * 0.9) * size.height, (3 + value(i, 5) * 5) * unit, Color(red: 1, green: 0.55 + value(i, 6) * 0.25, blue: 0.2).opacity((1 - life) * (0.55 + 0.4 * sin(t * 9 + Double(i) * 3))))
            }
            dot(size.width * 0.5, size.height * 1.12, size.width * 0.5, Color(red: 1, green: 0.4, blue: 0.1).opacity(0.13 + 0.03 * sin(t * 3)))
        case .fireworks:
            // Drei Raketen im Wechsel, jede leuchtet auf, sinkt und verglüht.
            let colors = [Color(red: 1, green: 0.8, blue: 0.4), Color(red: 1, green: 0.45, blue: 0.55), Color(red: 0.5, green: 0.8, blue: 1), Color(red: 0.75, green: 0.6, blue: 1)]
            for lane in 0..<3 {
                let length = 3.6 + Double(lane) * 0.9, turn = Int(t / length), life = t / length - Double(turn)
                let x = 0.12 + value(turn, 21 + lane) * 0.76, y = 0.12 + value(turn, 25 + lane) * 0.3, open = 1 - pow(1 - life, 3), reach = (130 + value(turn, 29 + lane) * 120) * unit, color = colors[(turn + lane) % 4]
                for i in 0..<30 {
                    let a = Double(i) / 30 * 2 * .pi, r = reach * open * (i % 2 == 0 ? 1 : 0.62)
                    dot(x * size.width + cos(a) * r, y * size.height + sin(a) * r + life * life * 60 * unit, (5 + 4 * (1 - life)) * unit, color.opacity(pow(1 - life, 1.4) * 0.95))
                }
                if life < 0.12 { dot(x * size.width, y * size.height, 90 * unit, .white.opacity(0.5 * (1 - life / 0.12))) }
            }
        case .lanterns:
            for i in 0..<14 {
                let deep = 0.45 + value(i, 4) * 0.55, y = 1.12 - (value(i, 1) + t * (0.008 + 0.012 * deep)).truncatingRemainder(dividingBy: 1.24), x = value(i, 3) + sin(t * 0.18 + Double(i)) * 0.025, s = 30 * unit * deep
                dot(x * size.width, y * size.height, s * 2.6, Color(red: 1, green: 0.6, blue: 0.25).opacity(0.28 * deep))
                let body = Path(roundedRect: CGRect(x: x * size.width - s * 0.5, y: y * size.height - s * 0.7, width: s, height: s * 1.4), cornerRadius: s * 0.35)
                c.fill(body, with: .linearGradient(Gradient(colors: [Color(red: 1, green: 0.5, blue: 0.2).opacity(0.5 * deep), Color(red: 1, green: 0.85, blue: 0.5).opacity((0.8 + 0.1 * sin(t * 4 + Double(i))) * deep)]), startPoint: CGPoint(x: 0, y: y * size.height - s * 0.7), endPoint: CGPoint(x: 0, y: y * size.height + s * 0.7)))
            }
        case .fireflies:
            for i in 0..<26 {
                let x = value(i, 1) + sin(t * (0.12 + value(i, 2) * 0.1) + Double(i)) * 0.07, y = 0.35 + value(i, 3) * 0.6 + cos(t * (0.1 + value(i, 4) * 0.1) + Double(i) * 2) * 0.06
                dot(x * size.width, y * size.height, (7 + value(i, 5) * 9) * unit, Color(red: 1, green: 0.95, blue: 0.5).opacity(max(0, sin(t * (0.7 + value(i, 6)) + Double(i) * 3)) * 0.9))
            }
        case .lights:
            for i in 0..<14 {
                let x = value(i, 1) + sin(t * 0.07 + Double(i)) * 0.05, y = value(i, 2) + cos(t * 0.06 + Double(i) * 2) * 0.05
                let color = [Color(red: 1, green: 0.75, blue: 0.4), Color(red: 1, green: 0.5, blue: 0.5), Color(red: 1, green: 0.9, blue: 0.7)][i % 3]
                dot(x * size.width, y * size.height, (50 + value(i, 3) * 110) * unit, color.opacity(0.10 + 0.08 * sin(t * 0.6 + Double(i))))
            }
        case .leak:
            dot(size.width * (0.05 + sin(t * 0.11) * 0.12), size.height * 0.15, size.width * 0.55, Color(red: 1, green: 0.55, blue: 0.25).opacity(0.20 + 0.06 * sin(t * 0.3)))
            dot(size.width * (1 + cos(t * 0.09) * 0.1), size.height * 0.9, size.width * 0.4, Color(red: 1, green: 0.3, blue: 0.4).opacity(0.13))
        }
    }
}
