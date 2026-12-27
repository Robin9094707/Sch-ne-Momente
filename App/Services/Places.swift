import MapKit
import UIKit

/// Ortsnamen und kleine Karten. Ergebnisse bleiben gespeichert, damit Apple nur einmal gefragt wird.
@MainActor @Observable final class Places {
    static let shared = Places()
    private var names: [String: String]
    private var maps: [String: UIImage] = [:]
    private let url = URL.applicationSupportDirectory.appending(path: "Orte.json")
    private let writer = DiskWriter()

    private init() { names = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:] }

    nonisolated static func key(_ c: CLLocationCoordinate2D) -> String { String(format: "%.2f,%.2f", c.latitude, c.longitude) }
    func known(_ c: CLLocationCoordinate2D) -> String? { names[Self.key(c)] }

    func name(_ location: CLLocation, wait: Double) async -> String? {
        let key = Self.key(location.coordinate)
        if let hit = names[key] { return hit }
        guard let request = MKReverseGeocodingRequest(location: location) else { return nil }
        request.preferredLocale = Locale(identifier: "de_DE")
        let timer = Task { try await Task.sleep(for: .seconds(wait)); request.cancel() }
        defer { timer.cancel() }
        guard let item = try? await request.mapItems.first, let name = item.addressRepresentations?.cityWithContext ?? item.name else { return nil }
        names[key] = name
        await writer.write(names, to: url)
        return name
    }

    /// Realistische Miniaturkarte aus der Luft.
    func map(_ c: CLLocationCoordinate2D, distance: Double = 14_000, size: CGSize = CGSize(width: 300, height: 300)) async -> UIImage? {
        let key = Self.key(c) + "-\(Int(distance))-\(Int(size.width))"
        if let hit = maps[key] { return hit }
        let o = MKMapSnapshotter.Options()
        o.camera = MKMapCamera(lookingAtCenter: c, fromDistance: distance, pitch: 45, heading: 20)
        o.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        o.size = size
        let shooter = MKMapSnapshotter(options: o)
        let timer = Task { try await Task.sleep(for: .seconds(8)); shooter.cancel() }
        defer { timer.cancel() }
        guard let image = try? await shooter.start().image else { return nil }
        if maps.count > 80 { maps.removeAll() }
        maps[key] = image
        return image
    }
}
