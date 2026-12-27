import SwiftUI

/// Ein Mensch durch die Jahre, in drei Gestalten: als Zeitreise, als Weg und als aufgehängte Abzüge.
struct YearsStage: View {
    let slide: Slide
    let name: String
    let years: [String]
    let size: CGSize
    let settings: ShowSettings
    let shown: Bool
    let isRunning: Bool
    let isStill: Bool
    @State private var i = 0

    private var n: Int { min(slide.items.count, years.count) }
    private var unit: CGFloat { sqrt(size.width * size.height) / 1440 }
    private var isWide: Bool { size.width > size.height }
    private var step: Int { isStill ? max(0, n - 1) : min(i, max(0, n - 1)) }

    var body: some View {
        Group {
            switch slide.variant % 3 {
            case 0: journey
            case 1: path
            default: cards
            }
        }
        .foregroundStyle(.white).shadow(color: .black.opacity(0.3), radius: 6 * unit)
        .task(id: isRunning) {
            guard isRunning, slide.variant % 3 == 0 else { return }
            let pause = max(1.8, (slide.duration(settings.duration) - 3) / Double(max(1, n)))
            while !Task.isCancelled, i < n - 1 {
                try? await Task.sleep(for: .seconds(pause))
                if !Task.isCancelled { withAnimation(.smooth(duration: 1.2)) { i += 1 } }
            }
        }
    }

    private func title(_ scale: CGFloat = 1) -> some View {
        VStack(spacing: 6 * unit) {
            Text(name).font(.system(size: max(30, 74 * unit * scale), weight: .semibold, design: .serif)).lineLimit(1).minimumScaleFactor(0.5)
            if !slide.info.subtitle.isEmpty { Text(slide.info.subtitle).font(.system(size: max(15, 28 * unit), weight: .medium)).opacity(0.8) }
        }
        .opacity(shown ? 1 : 0).animation(.smooth(duration: 1), value: shown)
    }

    // MARK: Zeitreise

    /// Ein großes Porträt wandelt sich von Jahr zu Jahr, darunter läuft die Zeit mit.
    private var journey: some View {
        let side = isWide ? min(size.height * 0.66, size.width * 0.42) : min(size.width * 0.82, size.height * 0.44)
        let layout = isWide ? AnyLayout(HStackLayout(spacing: 90 * unit)) : AnyLayout(VStackLayout(spacing: 30 * unit))
        return VStack(spacing: 54 * unit) {
            layout {
                ZStack {
                    ForEach(0..<n, id: \.self) { k in
                        if k == step {
                            PhotoCell(item: slide.items[k], size: CGSize(width: side, height: side), radius: 34 * unit, zoom: 1)
                                .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 1.05)), removal: .opacity))
                        }
                    }
                }
                .frame(width: side, height: side)
                .overlay { RoundedRectangle(cornerRadius: 34 * unit, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 2 * unit) }
                .shadow(color: .black.opacity(0.5), radius: 44 * unit, y: 20 * unit).scaleEffect(shown ? 1 : 0.94)
                VStack(spacing: 14 * unit) {
                    title()
                    Text(years.indices.contains(step) ? years[step] : "").font(.system(size: max(60, 190 * unit), weight: .light, design: .serif)).monospacedDigit().foregroundStyle(Theme.gold).contentTransition(.numericText())
                }
                .frame(width: isWide ? size.width * 0.38 : nil)
            }
            timeline
        }
    }

    private var timeline: some View {
        let width = size.width * (isWide ? 0.8 : 0.84), part = n > 1 ? CGFloat(step) / CGFloat(n - 1) : 0
        return ZStack(alignment: .topLeading) {
            Capsule().fill(.white.opacity(0.25)).frame(width: width, height: 4 * unit).offset(y: 12 * unit)
            Capsule().fill(Theme.gold).frame(width: max(4 * unit, width * part), height: 4 * unit).offset(y: 12 * unit)
            ForEach(0..<n, id: \.self) { k in
                let isOn = k <= step
                VStack(spacing: 10 * unit) {
                    Circle().fill(isOn ? Theme.gold : Color(white: 0.55)).frame(width: 28 * unit, height: 28 * unit).scaleEffect(k == step ? 1.25 : 0.8)
                    Text(years[k]).font(.system(size: max(13, 24 * unit), weight: k == step ? .bold : .medium)).monospacedDigit().opacity(isOn ? 1 : 0.6)
                }
                .frame(width: 120 * unit).offset(x: width * (n > 1 ? CGFloat(k) / CGFloat(n - 1) : 0) - 60 * unit)
            }
        }
        .frame(width: width, height: 76 * unit, alignment: .topLeading)
    }

    // MARK: Weg

    /// Die Porträts wachsen an einem goldenen Weg entlang, vom ältesten kleinen bis zum neuesten großen.
    private var path: some View {
        let spots = (0..<n).map(spot)
        return ZStack {
            Path { p in
                guard let first = spots.first else { return }
                p.move(to: first.0)
                for (a, b) in zip(spots, spots.dropFirst()) {
                    let mid = CGPoint(x: (a.0.x + b.0.x) / 2, y: (a.0.y + b.0.y) / 2)
                    p.addCurve(to: b.0, control1: isWide ? CGPoint(x: mid.x, y: a.0.y) : CGPoint(x: a.0.x, y: mid.y), control2: isWide ? CGPoint(x: mid.x, y: b.0.y) : CGPoint(x: b.0.x, y: mid.y))
                }
            }
            .trim(from: 0, to: shown ? 1 : 0).stroke(Theme.gold.opacity(0.85), style: StrokeStyle(lineWidth: 5 * unit, lineCap: .round))
            .animation(.easeInOut(duration: Double(n) * 0.6 + 0.6), value: shown)
            ForEach(0..<n, id: \.self) { k in
                let d = spots[k].1
                PhotoCell(item: slide.items[k], size: CGSize(width: d, height: d), radius: d / 2, zoom: 1)
                    .overlay { Circle().strokeBorder(Theme.gold, lineWidth: 5 * unit) }.shadow(color: .black.opacity(0.5), radius: 26 * unit, y: 12 * unit)
                    .overlay(alignment: .bottom) {
                        Text(years[k]).font(.system(size: max(17, 34 * unit), weight: .semibold, design: .serif)).monospacedDigit().foregroundStyle(.black)
                            .padding(.horizontal, 18 * unit).padding(.vertical, 5 * unit).background(Theme.gold, in: .capsule).fixedSize().offset(y: 20 * unit)
                    }
                    .scaleEffect(shown ? 1 : 0.4).opacity(shown ? 1 : 0).animation(.spring(duration: 0.9, bounce: 0.3).delay(0.2 + Double(k) * 0.55), value: shown)
                    .position(spots[k].0)
            }
            title().frame(maxWidth: size.width * 0.86).position(x: size.width / 2, y: size.height * (isWide ? 0.15 : 0.1))
        }
        .frame(width: size.width, height: size.height)
    }

    /// Mitte und Durchmesser. Die Kreise berühren sich nie.
    private func spot(_ k: Int) -> (CGPoint, CGFloat) {
        let late = n > 1 ? CGFloat(k) / CGFloat(n - 1) : 1, place = (CGFloat(k) + 0.5) / CGFloat(max(1, n))
        if isWide {
            let d = min(size.width * 0.9 / CGFloat(max(1, n)), size.height * 0.46) * (0.66 + 0.26 * late)
            return (CGPoint(x: size.width * (0.03 + 0.94 * place), y: size.height * (0.7 - 0.13 * late + (k % 2 == 0 ? 0.02 : -0.02))), d)
        }
        let d = min(size.height * 0.76 / CGFloat(max(1, n)), size.width * 0.42) * (0.72 + 0.2 * late)
        return (CGPoint(x: size.width * (k % 2 == 0 ? 0.3 : 0.7), y: size.height * (0.18 + 0.78 * place)), d)
    }

    // MARK: Abzüge

    /// Abzüge mit Jahreszahl in Handschrift. Die ältesten sind leicht verblasst.
    private var cards: some View {
        let columns = isWide ? n : 2, rows = max(1, (n + columns - 1) / columns)
        let side = isWide ? min(size.width * 0.86 / CGFloat(max(1, n)) - 44 * unit, size.height * 0.48) : min(size.width * 0.4, size.height * 0.62 / CGFloat(rows) - 90 * unit)
        return VStack(spacing: 44 * unit) {
            title()
            VStack(spacing: 24 * unit) {
                ForEach(0..<rows, id: \.self) { r in
                    HStack(spacing: 18 * unit) {
                        ForEach(r * columns..<min(n, (r + 1) * columns), id: \.self) { k in
                            let late = n > 1 ? Double(k) / Double(n - 1) : 1, tilt = Double((k * 37 + Int(slide.seed % 11)) % 7) - 3
                            VStack(spacing: 4 * unit) {
                                PhotoCell(item: slide.items[k], size: CGSize(width: side, height: side), radius: 3 * unit, zoom: 1).saturation(0.4 + 0.6 * late).overlay { Color(red: 0.75, green: 0.55, blue: 0.3).opacity(0.18 * (1 - late)) }
                                Text(years[k]).font(.custom("SnellRoundhand-Bold", size: max(20, 46 * unit))).foregroundStyle(Color(red: 0.2, green: 0.16, blue: 0.14)).frame(height: 58 * unit)
                            }
                            .padding(13 * unit).background(Color(red: 0.98, green: 0.97, blue: 0.94), in: .rect(cornerRadius: 5 * unit))
                            .shadow(color: .black.opacity(0.45), radius: 24 * unit, y: 14 * unit).rotationEffect(.degrees(shown ? tilt : tilt * 5))
                            .offset(y: shown ? 0 : -size.height * 0.9).animation(.spring(duration: 1.1, bounce: 0.22).delay(0.2 + Double(k) * 0.35), value: shown)
                        }
                    }
                }
            }
        }
    }
}
