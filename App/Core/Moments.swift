import CoreLocation
import Photos

/// Fasst Fotos zu zusammenhängenden Momenten zusammen und legt die Reihenfolge fest.
enum Moments {
    @concurrent static func arrange(_ assets: [PHAsset], order: ShowOrder) async -> [[PHAsset]] {
        let sorted = assets.sorted { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }
        switch order {
        case .random:
            let mixed = sorted.shuffled()
            return stride(from: 0, to: mixed.count, by: 9).map { Array(mixed[$0..<min($0 + 9, mixed.count)]) }
        case .oldest: return cluster(sorted)
        case .newest: return cluster(sorted).reversed()
        case .story: return cluster(sorted).shuffled()
        case .today:
            let calendar = Calendar.current, today = calendar.ordinality(of: .day, in: .year, for: .now) ?? 1
            func distance(_ m: [PHAsset]) -> Int {
                guard let d = m.first?.creationDate, let day = calendar.ordinality(of: .day, in: .year, for: d) else { return 400 }
                let x = abs(day - today)
                return min(x, 365 - min(x, 365)) / 10 // in Zehn-Tages-Stufen, innerhalb davon gemischt
            }
            return cluster(sorted).shuffled().map { ($0, distance($0)) }.sorted { $0.1 < $1.1 }.map(\.0)
        }
    }

    static func cluster(_ sorted: [PHAsset]) -> [[PHAsset]] {
        var out: [[PHAsset]] = [], current: [PHAsset] = []
        for a in sorted {
            if let last = current.last, splits(last, a) || current.count >= 40 { out.append(current); current = [] }
            // Serienaufnahmen: höchstens ein Bild alle zwei Sekunden.
            if let last = current.last, let x = last.creationDate, let y = a.creationDate, y.timeIntervalSince(x) < 2, last.mediaType == .image, a.mediaType == .image {
                if a.isFavorite && !last.isFavorite { current[current.count - 1] = a }
                continue
            }
            current.append(a)
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    private static func splits(_ a: PHAsset, _ b: PHAsset) -> Bool {
        guard let x = a.creationDate, let y = b.creationDate else { return true }
        if y.timeIntervalSince(x) > 9 * 3600 { return true }
        if let p = a.location, let q = b.location, p.distance(from: q) > 60_000 { return true }
        return false
    }
}
