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
