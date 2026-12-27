import AVFoundation
import MediaIntelligence
import Photos
import UIKit

/// Geht die ganze Mediathek einmal durch: Gesichter, Bildinhalt, Qualität und Video-Highlights.
/// Jeder Schritt wird sofort gespeichert – nach einem Neustart geht es genau dort weiter.
actor Indexer {
    struct FaceRef: Codable, Sendable { let id: String; let asset: String; let box: CGRect }
    struct Cluster: Codable, Sendable { let id: String; let faces: [FaceRef] }
    struct Update: Sendable {
        var done: Int
        var total: Int
        var insights: [Insight] = []
        var videos: [VideoInsight] = []
        var clusters: [Cluster]?
        /// Aus iCloud gerade nicht ladbar, wird beim nächsten Mal nachgeholt.
        var waiting = 0
    }
    struct Saved: Sendable { var insights: [Insight]; var videos: [VideoInsight]; var clusters: [Cluster] }

    private static let folder = URL.applicationSupportDirectory.appending(path: "Gesichter", directoryHint: .isDirectory)
    private static let database = folder.appending(path: "Analyse", directoryHint: .isDirectory)
    private static let clusterFile = folder.appending(path: "index.json")
    private static let seenFile = folder.appending(path: "gesehen.json") // Stand aus Version 1
    private static let faceLog = LineLog<String>(url: folder.appending(path: "gesichter.jsonl"))
    private static let photoLog = LineLog<Insight>(url: .applicationSupportDirectory.appending(path: "Index/fotos.jsonl"))
    private static let videoLog = LineLog<VideoInsight>(url: .applicationSupportDirectory.appending(path: "Index/videos.jsonl"))
    private var analyzer: FaceGroupAnalyzer?

    @concurrent static func saved() async -> Saved {
        let clusters = (try? Data(contentsOf: clusterFile)).flatMap { try? JSONDecoder().decode([Cluster].self, from: $0) } ?? []
        return Saved(insights: photoLog.load(), videos: videoLog.load(), clusters: clusters)
    }

    /// Vergisst alles, was die eigene Analyse gelernt hat.
    func reset() async {
        analyzer = nil
        try? await FaceGroupAnalyzer.purge(workingDirectory: Self.database)
        try? FileManager.default.removeItem(at: Self.folder)
        Self.photoLog.erase(); Self.videoLog.erase(); VectorStore.shared.erase()
    }

    func run(needsFaces: Bool, known: Set<String>, knownVideos: Set<String>, clipLimit: Double, isBusy: @escaping @Sendable () async -> Bool, mayWork: @escaping @Sendable () async -> Bool, report: @escaping @Sendable (Update) async -> Void) async throws {
        let library = await PhotoLibrary.everything()
        let photos = library.filter { $0.mediaType == .image }
        // Sehr lange Videos sind fast nie schöne Momente und würden viel laden.
        let videos = library.filter { $0.mediaType == .video && $0.duration >= 3 && $0.duration <= 600 }
        var hasFaces: Set<String> = []
        var analyzer: FaceGroupAnalyzer?
        if needsFaces {
            try FileManager.default.createDirectory(at: Self.database, withIntermediateDirectories: true)
            let a = try self.analyzer ?? FaceGroupAnalyzer(workingDirectory: Self.database)
            self.analyzer = a; analyzer = a
            hasFaces = Set(Self.faceLog.load())
            if let old = (try? Data(contentsOf: Self.seenFile)).flatMap({ try? JSONDecoder().decode([String].self, from: $0) }) { hasFaces.formUnion(old) }
        }
        let total = photos.count + videos.count

        // Favoriten zuerst, dann quer durch alle Jahre: So tauchen die wichtigsten Menschen sofort auf.
        var random = SeededRandom(7)
        let openPhotos = photos.filter { !known.contains($0.localIdentifier) || (needsFaces && !hasFaces.contains($0.localIdentifier)) }
        let queue = openPhotos.filter(\.isFavorite).shuffled(using: &random) + openPhotos.filter { !$0.isFavorite }.shuffled(using: &random)
        let openVideos = videos.filter { !knownVideos.contains($0.localIdentifier) || (needsFaces && !hasFaces.contains($0.localIdentifier)) }.shuffled(using: &random)
        var done = total - queue.count - openVideos.count, waiting = 0
        await report(Update(done: done, total: total))

        let temp = FileManager.default.temporaryDirectory.appending(path: "scan", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: temp)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }

        var nextGrouping = 60, sinceGrouping = 0
        func group(force: Bool) async throws -> [Cluster]? {
            guard let analyzer, force || sinceGrouping >= nextGrouping, sinceGrouping > 0 || !FileManager.default.fileExists(atPath: Self.clusterFile.path(percentEncoded: false)) else { return nil }
            sinceGrouping = 0
            nextGrouping = min(1500, nextGrouping * 2)
            try await analyzer.update()
            var out: [Cluster] = []
            for try await (entity, faces) in analyzer.allFacesByEntityID {
                out.append(Cluster(id: entity.rawValue, faces: faces.map { FaceRef(id: $0.id.rawValue, asset: $0.assetID.rawValue, box: $0.bounds) }))
            }
            try? JSONEncoder().encode(out).write(to: Self.clusterFile, options: .atomic)
            return out
        }
        // Wurde die App beim letzten Mal vor dem Gruppieren beendet, holen wir das jetzt nach.
        if let analyzer, await analyzer.state == .stale { sinceGrouping = 1; await report(Update(done: done, total: total, clusters: try await group(force: true))) }

        func pauseIfNeeded() async throws {
            try Task.checkCancellation()
            while true {
                let cool = ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue
                if cool, await mayWork() { return }
                try await Task.sleep(for: .seconds(4))
            }
        }

        // Läuft gerade eine Show, geht es in kleinen Häppchen voran, damit alles flüssig bleibt.
        let hasMeaning = MeaningModel.isAvailable, vectors = hasMeaning ? VectorStore.shared.ids : []
        var start = 0
        while start < queue.count {
            try await pauseIfNeeded()
            let gentle = await isBusy(), step = gentle ? 6 : 24
            if gentle { try await Task.sleep(for: .milliseconds(600)) }
            let batch = queue[start..<min(start + step, queue.count)]
            defer { start += step }
            let results = await withTaskGroup(of: (String, Insight?, MediaIntelligenceImageAsset?).self) { group in
                for asset in batch {
                    let id = asset.localIdentifier, needsInsight = !known.contains(id), needsFace = needsFaces && !hasFaces.contains(id)
                    group.addTask {
                        guard let r = await ImageLoader.shared.load(asset, maxPixel: 900, timeout: 15), r.isFull else { return (id, nil, nil) }
                        if hasMeaning, !vectors.contains(id), let cg = r.image.cgImage { VectorStore.shared.append([(id, await MeaningModel.shared.vector(cg, orientation: CGImagePropertyOrientation(r.image.imageOrientation)) ?? [Float](repeating: 0, count: 512))]) }
                        let face = needsFace ? Self.input(r.image, id: id, in: temp) : nil
                        let insight = needsInsight ? await PhotoAnalyzer.analyze(r.image, id: id, on: .index, timeout: 600) : nil
                        return (id, insight, face)
                    }
                }
                return await group.reduce(into: []) { $0.append($1) }
            }
            let insights = results.compactMap(\.1), inputs = results.compactMap(\.2)
            try Self.photoLog.append(insights)
            if let analyzer, !inputs.isEmpty {
                try await Self.insert(inputs, into: analyzer)
                try Self.faceLog.append(inputs.map(\.id.rawValue))
            }
            waiting += results.filter { $0.1 == nil && $0.2 == nil }.count
            done += batch.count
            sinceGrouping += inputs.count
            await report(Update(done: done, total: total, insights: insights, clusters: try await group(force: start + step >= queue.count), waiting: waiting))
        }

        for video in openVideos {
            try await pauseIfNeeded()
            done += 1
            let id = video.localIdentifier
            guard let asset = await ImageLoader.shared.video(video, timeout: 60) as? AVURLAsset else { waiting += 1; await report(Update(done: done, total: total, waiting: waiting)); continue }
            var clips = await Self.highlights(asset, length: video.duration, limit: clipLimit)
            var inputs: [MediaIntelligenceImageAsset] = []
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 900, height: 900)
            for i in clips.indices {
                guard let frame = try? await generator.image(at: CMTime(seconds: clips[i].start + clips[i].length / 2, preferredTimescale: 600)).image else { continue }
                let image = UIImage(cgImage: frame)
                if hasMeaning, let v = await MeaningModel.shared.vector(frame, orientation: .up) { VectorStore.shared.append([(VideoClip.faceID(video: id, index: i), v)]) }
                clips[i].faces = await PhotoAnalyzer.analyze(image, id: id, on: .index, timeout: 600)?.faces ?? 0
                if needsFaces, let input = Self.input(image, id: VideoClip.faceID(video: id, index: i), in: temp) { inputs.append(input) }
            }
            let insight = VideoInsight(id: id, clips: clips)
            try Self.videoLog.append([insight])
            if let analyzer {
                if !inputs.isEmpty { try await Self.insert(inputs, into: analyzer) }
                try Self.faceLog.append([id])
                sinceGrouping += inputs.count
            }
            await report(Update(done: done, total: total, videos: [insight], clusters: try await group(force: video == openVideos.last), waiting: waiting))
        }
        await report(Update(done: total, total: total, clusters: try await group(force: true), waiting: waiting))
    }

    /// Findet mit Apples VideoAnalyzer die Höhepunkte; ohne Ergebnis hilft das beste Einzelbild.
    private static func highlights(_ asset: AVURLAsset, length: Double, limit: Double) async -> [VideoClip] {
        let video = MediaIntelligenceVideoAsset(id: .init(asset.url.absoluteString), kind: .url(asset.url))
        var clips: [VideoClip] = []
        if let (highlight, keyFrame) = try? await VideoAnalyzer.shared.analyze(video, for: HighlightAnalysisRequest(), KeyFrameAnalysisRequest()) {
            if let result = try? highlight.get() {
                clips = result.highlights.compactMap { VideoClip.trimmed(start: $0.start.seconds, length: $0.duration.seconds, limit: limit, videoLength: length) }
            }
            if clips.isEmpty, let key = try? keyFrame.get(), key.timestamp.isNumeric {
                clips = [VideoClip.around(key.timestamp.seconds, limit: limit, videoLength: length)].compactMap { $0 }
            }
        }
        if clips.isEmpty { clips = [VideoClip.around(length / 2, limit: limit, videoLength: length)].compactMap { $0 } }
        return Array(clips.prefix(3))
    }

    private static func input(_ image: UIImage, id: String, in folder: URL) -> MediaIntelligenceImageAsset? {
        let url = folder.appending(path: UUID().uuidString + ".jpg")
        guard let data = image.jpegData(compressionQuality: 0.85), (try? data.write(to: url)) != nil else { return nil }
        return MediaIntelligenceImageAsset(id: .init(id), kind: .url(url))
    }

    private static func insert(_ inputs: [MediaIntelligenceImageAsset], into analyzer: FaceGroupAnalyzer) async throws {
        defer { for i in inputs { if case .url(let url) = i.kind { try? FileManager.default.removeItem(at: url) } } }
        for try await _ in try await analyzer.insertOrUpdateAssets(inputs) {}
    }
}
