import MediaIntelligence
import Photos
import UIKit

/// Eigene Gesichtsgruppierung mit Apples MediaIntelligence-Framework (neu in iOS 27).
/// Läuft komplett auf dem Gerät und merkt sich den Fortschritt zwischen App-Starts.
actor FaceScanner {
    struct FaceRef: Codable, Sendable { let id: String; let asset: String; let box: CGRect }
    struct Cluster: Codable, Sendable { let id: String; let faces: [FaceRef] }
    struct Update: Sendable { var done: Int; var total: Int; var clusters: [Cluster]? }

    private static let folder = URL.applicationSupportDirectory.appending(path: "Gesichter", directoryHint: .isDirectory)
    private static let database = folder.appending(path: "Analyse", directoryHint: .isDirectory)
    private static let index = folder.appending(path: "index.json")
    private static let seenFile = folder.appending(path: "gesehen.json")
    private var analyzer: FaceGroupAnalyzer?

    static func cached() -> [Cluster] {
        (try? Data(contentsOf: index)).flatMap { try? JSONDecoder().decode([Cluster].self, from: $0) } ?? []
    }

    func reset() async throws {
        analyzer = nil
        try? await FaceGroupAnalyzer.purge(workingDirectory: Self.database)
        try? FileManager.default.removeItem(at: Self.folder)
    }

    func scan(_ all: [PHAsset], report: @escaping @Sendable (Update) async -> Void) async throws {
        try FileManager.default.createDirectory(at: Self.database, withIntermediateDirectories: true)
        let analyzer = try self.analyzer ?? FaceGroupAnalyzer(workingDirectory: Self.database)
        self.analyzer = analyzer
        var seen = Set((try? Data(contentsOf: Self.seenFile)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [])

        // Favoriten zuerst, dann quer durch alle Jahre: So tauchen die wichtigsten Menschen sofort auf.
        var random = SeededRandom(7)
        let open = all.filter { !seen.contains($0.localIdentifier) }
        let queue = open.filter(\.isFavorite).shuffled(using: &random) + open.filter { !$0.isFavorite }.shuffled(using: &random)
        let total = all.count
        await report(Update(done: total - queue.count, total: total))
        guard !queue.isEmpty else { return }

        let temp = FileManager.default.temporaryDirectory.appending(path: "scan", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: temp)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        var fresh = 0, nextUpdate = 60, sinceUpdate = 0
        for start in stride(from: 0, to: queue.count, by: 24) {
            try Task.checkCancellation()
            while ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue { try await Task.sleep(for: .seconds(10)) }
            let batch = queue[start..<min(start + 24, queue.count)]
            let inputs = await withTaskGroup(of: MediaIntelligenceImageAsset?.self) { group in
                for asset in batch {
                    group.addTask {
                        guard let r = await ImageLoader.shared.load(asset, maxPixel: 900, timeout: 15), r.isFull,
                              let data = r.image.jpegData(compressionQuality: 0.85) else { return nil }
                        let url = temp.appending(path: UUID().uuidString + ".jpg")
                        guard (try? data.write(to: url)) != nil else { return nil }
                        return MediaIntelligenceImageAsset(id: .init(asset.localIdentifier), kind: .url(url))
                    }
                }
                return await group.reduce(into: [MediaIntelligenceImageAsset]()) { if let a = $1 { $0.append(a) } }
            }
            if !inputs.isEmpty {
                for try await _ in try await analyzer.insertOrUpdateAssets(inputs) {}
                for input in inputs {
                    seen.insert(input.id.rawValue)
                    if case .url(let url) = input.kind { try? FileManager.default.removeItem(at: url) }
                }
            }
            fresh += batch.count
            sinceUpdate += batch.count
            let isLast = start + 24 >= queue.count
            if sinceUpdate >= nextUpdate || isLast {
                sinceUpdate = 0
                nextUpdate = min(1500, nextUpdate * 2)
                try await analyzer.update()
                let clusters = try await snapshot(analyzer)
                try? JSONEncoder().encode(clusters).write(to: Self.index, options: .atomic)
                try? JSONEncoder().encode(Array(seen)).write(to: Self.seenFile, options: .atomic)
                await report(Update(done: total - queue.count + fresh, total: total, clusters: clusters))
            } else {
                await report(Update(done: total - queue.count + fresh, total: total))
            }
        }
    }

    private func snapshot(_ analyzer: FaceGroupAnalyzer) async throws -> [Cluster] {
        var out: [Cluster] = []
        for try await (entity, faces) in analyzer.allFacesByEntityID {
            out.append(Cluster(id: entity.rawValue, faces: faces.map { FaceRef(id: $0.id.rawValue, asset: $0.assetID.rawValue, box: $0.bounds) }))
        }
        return out
    }
}
