import CoreLocation
import Foundation

/// Erkennt Reisen: mehrere Tage mit Fotos weit weg von zu Hause.
enum Trips {
    struct Shot { var date: Date; var latitude: Double; var longitude: Double }
    struct Trip: Equatable { var start: Date; var end: Date; var range: ClosedRange<Int>; var middle: Int; var kilometers: Double }

    static func distance(_ a: Shot, _ lat: Double, _ lon: Double) -> Double {
        let r = Double.pi / 180, x = (a.longitude - lon) * r * cos((a.latitude + lat) / 2 * r), y = (a.latitude - lat) * r
        return hypot(x, y) * 6371
    }

    /// Zuhause ist dort, wo an den meisten verschiedenen Tagen fotografiert wurde.
    static func home(_ shots: [Shot]) -> (Double, Double)? {
        var days: [String: Set<Int>] = [:], center: [String: (Double, Double)] = [:]
        for s in shots {
            let k = "\(Int((s.latitude * 5).rounded())),\(Int((s.longitude * 4).rounded()))"
            days[k, default: []].insert(Int(s.date.timeIntervalSince1970 / 86400)); if center[k] == nil { center[k] = (s.latitude, s.longitude) }
        }
        return days.max { ($0.value.count, $0.key) < ($1.value.count, $1.key) }.flatMap { center[$0.key] }
    }

    /// - Parameter shots: nach Datum sortiert.
    static func find(_ shots: [Shot]) -> [Trip] {
        guard let h = home(shots) else { return [] }
        var out: [Trip] = [], first: Int?, last = 0, far = 0.0
        func close() {
            defer { first = nil; far = 0 }
            guard let f = first, last - f + 1 >= 8, shots[last].date.timeIntervalSince(shots[f].date) > 20 * 3600 else { return }
            out.append(Trip(start: shots[f].date, end: shots[last].date, range: f...last, middle: (f + last) / 2, kilometers: far))
        }
        for (i, s) in shots.enumerated() {
            let d = distance(s, h.0, h.1)
            if d < 70 { close(); continue }
            if first != nil, s.date.timeIntervalSince(shots[last].date) > 3 * 86400 || shots[last].date.timeIntervalSince(shots[first!].date) > 45 * 86400 { close() }
            if first == nil { first = i }
            last = i; far = max(far, d)
        }
        close()
        return out
    }
}
