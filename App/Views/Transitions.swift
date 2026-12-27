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
        case .swing: content.rotationEffect(.degrees(q * -14), anchor: .top).scaleEffect(1 + q * 0.3).opacity(min(1, p * 2.2))
        case .rise: content.scaleEffect(1 - q * 0.08).visualEffect { v, g in v.offset(y: g.size.height * q) }.shadow(color: .black.opacity(0.5 * q), radius: 40)
        case .prism: content.hueRotation(.degrees(q * 150)).saturation(1 + q * 1.2).blur(radius: q * 14).scaleEffect(1 + q * 0.12).opacity(min(1, p * 1.8))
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
        .blendMode(kind == .grain ? .overlay : kind == .petals || kind == .confetti ? .normal : .plusLighter)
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
