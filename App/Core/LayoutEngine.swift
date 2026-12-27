import CoreGraphics

struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

struct LayoutItem {
    var aspect: CGFloat
    /// Bereich mit Gesichtern bzw. Hauptmotiv, normiert, Ursprung oben links.
    var focus: CGRect?
}

/// Sucht für beliebig viele Fotos und jede Bildschirmform eine lückenlose Aufteilung,
/// bei der möglichst wenig – und vor allem kein Gesicht – abgeschnitten wird.
enum LayoutEngine {
    private indirect enum Node {
        case leaf(Int)
        case row(Node, Node)
        case column(Node, Node)
    }

    static func mosaic(items: [LayoutItem], in size: CGSize, gap: CGFloat, margin: CGFloat, seed: UInt64) -> [CGRect] {
        guard !items.isEmpty, size.width > 1, size.height > 1 else { return [] }
        let canvas = CGRect(origin: .zero, size: size).insetBy(dx: max(0, margin - gap / 2), dy: max(0, margin - gap / 2))
        var random = SeededRandom(seed)
        var best: (score: CGFloat, rects: [CGRect])?
        for _ in 0..<(items.count == 1 ? 1 : 500) {
            let tree = build(Array(items.indices).shuffled(using: &random)[...], &random)
            var rects = [CGRect](repeating: .zero, count: items.count)
            place(tree, in: canvas, items: items, into: &rects)
            let value = score(rects, items: items, canvas: canvas)
            if best == nil || value < best!.score { best = (value, rects) }
        }
        return best!.rects.map { $0.insetBy(dx: gap / 2, dy: gap / 2) }
    }

    private static func build(_ indexes: ArraySlice<Int>, _ random: inout SeededRandom) -> Node {
        guard indexes.count > 1 else { return .leaf(indexes.first!) }
        let cut = indexes.startIndex + Int.random(in: 1..<indexes.count, using: &random)
        let a = build(indexes[..<cut], &random), b = build(indexes[cut...], &random)
        return Bool.random(using: &random) ? .row(a, b) : .column(a, b)
    }

    private static func aspect(_ node: Node, _ items: [LayoutItem]) -> CGFloat {
        switch node {
        case .leaf(let i): items[i].aspect
        case .row(let a, let b): aspect(a, items) + aspect(b, items)
        case .column(let a, let b): 1 / (1 / aspect(a, items) + 1 / aspect(b, items))
        }
    }

    private static func place(_ node: Node, in r: CGRect, items: [LayoutItem], into out: inout [CGRect]) {
        switch node {
        case .leaf(let i): out[i] = r
        case .row(let a, let b):
            let wa = aspect(a, items), w = r.width * wa / (wa + aspect(b, items))
            place(a, in: CGRect(x: r.minX, y: r.minY, width: w, height: r.height), items: items, into: &out)
            place(b, in: CGRect(x: r.minX + w, y: r.minY, width: r.width - w, height: r.height), items: items, into: &out)
        case .column(let a, let b):
            let ha = 1 / aspect(a, items), h = r.height * ha / (ha + 1 / aspect(b, items))
            place(a, in: CGRect(x: r.minX, y: r.minY, width: r.width, height: h), items: items, into: &out)
            place(b, in: CGRect(x: r.minX, y: r.minY + h, width: r.width, height: r.height - h), items: items, into: &out)
        }
    }

    private static func score(_ rects: [CGRect], items: [LayoutItem], canvas: CGRect) -> CGFloat {
        var total: CGFloat = 0, worst: CGFloat = 0, smallest = CGFloat.infinity
        for (rect, item) in zip(rects, items) {
            let cell = rect.width / max(rect.height, 1)
            let keepX = min(1, cell / item.aspect), keepY = min(1, item.aspect / cell)
            var loss = 1 - keepX * keepY
            if let f = item.focus { loss += 3 * max(0, f.width - keepX) + 3 * max(0, f.height - keepY) }
            total += loss
            worst = max(worst, loss)
            smallest = min(smallest, rect.width * rect.height)
        }
        let n = CGFloat(items.count), fair = canvas.width * canvas.height / n
        return total / n + worst * worst * 1.5 + max(0, 0.45 - smallest / fair) * 2
    }

    /// Lage des Fotos in der Zelle, bei der kein Gesicht angeschnitten wird. Geht das beim Füllen nicht,
    /// wird das Foto kleiner, bis alle wichtigen Gesichter ganz zu sehen sind.
    /// - Parameter inset: Rand der Zelle, den schräge Kanten verdecken.
    /// - Returns: Lage und der größte Zoom um den Fokus, bei dem alles ganz bleibt.
    static func frame(aspect: CGFloat, cell: CGSize, focus: CGRect?, faces: [CGRect], inset: CGSize = .zero) -> (rect: CGRect, maxZoom: CGFloat) {
        let base = fill(aspect: aspect, cell: cell, focus: focus)
        guard !faces.isEmpty, cell.width > 0, cell.height > 0, aspect > 0 else { return (base, .infinity) }
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1), largest = faces.map { $0.width * $0.height }.max()!
        // Haare, Kinn und etwas Luft gehören dazu.
        let heads = faces.map { ($0.width * $0.height / largest, CGRect(x: $0.minX - $0.width * 0.14, y: $0.minY - $0.height * 0.32, width: $0.width * 1.28, height: $0.height * 1.46).intersection(unit)) }
        let window = CGRect(origin: .zero, size: cell).insetBy(dx: min(inset.width, cell.width * 0.3), dy: min(inset.height, cell.height * 0.3))
        func cost(_ r: CGRect) -> CGFloat {
            heads.reduce(0) { sum, h in
                let (weight, box) = h, f = CGRect(x: r.minX + box.minX * r.width, y: r.minY + box.minY * r.height, width: box.width * r.width, height: box.height * r.height)
                // Was am Rand des Fotos selbst endet, lässt sich nicht retten.
                let seen = f.intersection(window), part = seen.isNull ? 0 : seen.width * seen.height / max(f.width * f.height, 0.0001)
                if part > 0.995 { return sum }
                return sum + (part < 0.02 ? (weight > 0.3 ? 5 : 0.2) : 10 * max(0.3, weight))
            }
        }
        func options(_ side: CGFloat, _ room: CGFloat, _ lo: CGFloat, _ hi: CGFloat, _ start: CGFloat, _ edges: [(CGFloat, CGFloat)]) -> [CGFloat] {
            if side <= room + 0.01 { return [(room - side) / 2] }
            let all = [start] + edges.flatMap { [lo - $0.0 * side + 0.5, hi - $0.1 * side - 0.5] }
            return all.map { min(0, max(room - side, $0)) }
        }
        let whole = min(cell.width / base.width, cell.height / base.height)
        let edgesX = heads.map { ($0.1.minX, $0.1.maxX) } + [heads.reduce(heads[0].1) { $0.union($1.1) }].map { ($0.minX, $0.maxX) }
        let edgesY = heads.map { ($0.1.minY, $0.1.maxY) } + [heads.reduce(heads[0].1) { $0.union($1.1) }].map { ($0.minY, $0.maxY) }
        var best = base, bestCost = CGFloat.infinity
        search: for step in 0...12 {
            let k = 1 - (1 - whole) * CGFloat(step) / 12, w = base.width * k, h = base.height * k
            let startX = base.midX - w / 2, startY = base.midY - h / 2
            for x in options(w, cell.width, window.minX, window.maxX, startX, edgesX) { for y in options(h, cell.height, window.minY, window.maxY, startY, edgesY) {
                let r = CGRect(x: x, y: y, width: w, height: h)
                let c = cost(r) + CGFloat(step) * 0.05 + (abs(x - startX) / cell.width + abs(y - startY) / cell.height) * 0.04
                if c < bestCost { best = r; bestCost = c }
            } }
            if bestCost < 1.5 { break search }
        }
        let c = focus.map { CGPoint(x: best.minX + $0.midX * best.width, y: best.minY + $0.midY * best.height) } ?? CGPoint(x: best.midX, y: best.midY)
        // Liegt der Mittelpunkt außerhalb, schöbe jeder Zoom die Gesichter hinaus.
        var zoom: CGFloat = window.contains(c) ? .infinity : 1
        func inside(_ b: CGRect) -> CGRect? {
            let f = CGRect(x: best.minX + b.minX * best.width, y: best.minY + b.minY * best.height, width: b.width * best.width, height: b.height * best.height)
            return window.insetBy(dx: -max(1, f.width * 0.05), dy: -max(1, f.height * 0.05)).contains(f) ? f : nil
        }
        for (i, face) in faces.enumerated() {
            // Fehlt schon etwas Luft über dem Kopf, zählt das Gesicht selbst.
            guard let f = inside(heads[i].1) ?? inside(face) else { continue }
            if f.maxX > c.x { zoom = min(zoom, (window.maxX - c.x) / (f.maxX - c.x)) }
            if f.minX < c.x { zoom = min(zoom, (c.x - window.minX) / (c.x - f.minX)) }
            if f.maxY > c.y { zoom = min(zoom, (window.maxY - c.y) / (f.maxY - c.y)) }
            if f.minY < c.y { zoom = min(zoom, (c.y - window.minY) / (c.y - f.minY)) }
        }
        return (best, max(1, zoom))
    }

    /// Lage des ganzen Fotos relativ zur Zelle, sodass die Zelle gefüllt und der Fokus sichtbar ist.
    static func fill(aspect: CGFloat, cell: CGSize, focus: CGRect?) -> CGRect {
        guard cell.width > 0, cell.height > 0, aspect > 0 else { return CGRect(origin: .zero, size: cell) }
        let size = cell.width / cell.height > aspect
            ? CGSize(width: cell.width, height: cell.width / aspect)
            : CGSize(width: cell.height * aspect, height: cell.height)
        let c = focus.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: 0.5, y: 0.45)
        let x = min(0, max(cell.width - size.width, cell.width * 0.5 - c.x * size.width))
        let y = min(0, max(cell.height - size.height, cell.height * 0.44 - c.y * size.height))
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }
}
