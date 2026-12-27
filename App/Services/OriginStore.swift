import ImageIO
import Photos
import SwiftUI

/// Prüft einmal für jedes Bild, ob es aus einer Kamera stammt. Lädt dafür nie etwas aus iCloud.
@MainActor @Observable final class OriginStore {
    private struct Entry: Codable, Sendable { let id: String; let kind: PhotoOrigin }
    nonisolated private static let log = LineLog<Entry>(url: .applicationSupportDirectory.appending(path: "Index/herkunft.jsonl"))
    private(set) var known: [String: PhotoOrigin] = [:]
    private(set) var done = 0
    private(set) var total = 0
    private(set) var isChecking = false
    /// Aufnahmen, zu denen die Mediathek nicht geantwortet hat.
    private(set) var stuck: [String] = []
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var hasLoaded = false

    func load() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        known = await Task.detached { Dictionary(Self.log.load().map { ($0.id, $0.kind) }, uniquingKeysWith: { $1 }) }.value
    }

    var screens: Set<String> { Set(known.filter { $0.value == .screen }.keys) }
    /// Alles, was bei dieser Einstellung vorkommen darf, `nil` = keine Einschränkung.
    func real(_ r: Realness) -> Set<String>? { r == .all ? nil : Set(known.filter { $0.value.fits(r) }.keys) }
    func count(_ r: Realness) -> Int { r == .all ? max(total, known.count) - known.values.count { $0 == .screen } : known.values.count { $0.fits(r) } }

    func check() {
        guard hasLoaded, !isChecking else { return }
        isChecking = true
        Task {
            defer { isChecking = false }
            let old = Set(known.keys), all = await PhotoLibrary.everything(), open = all.filter { !old.contains($0.localIdentifier) }
            total = all.count; done = all.count - open.count; stuck = []
            guard !open.isEmpty else { return }
            var start = 0, told = 0
            while start < open.count {
                let part = Array(open[start..<min(start + 24, open.count)])
                let found = await withTaskGroup(of: (String, PhotoOrigin?).self) { group in
                    for a in part { group.addTask { (a.localIdentifier, await Self.origin(a)) } }
                    return await group.reduce(into: [(String, PhotoOrigin?)]()) { $0.append($1) }
                }
                let entries = found.compactMap { id, kind in kind.map { Entry(id: id, kind: $0) } }
                try? Self.log.append(entries)
                for e in entries { known[e.id] = e.kind }
                // Wer nicht antwortet, hält die übrigen nicht auf und wird beim nächsten Start erneut gefragt.
                stuck += found.filter { $0.1 == nil }.map(\.0)
                start += part.count; done += part.count
                // Nicht nach jedem Häppchen alles neu ordnen, das kostet bei großen Mediatheken Zeit.
                if start >= 240, start >= told * 3 { told = start; onChange?() }
            }
            onChange?()
        }
    }

    /// Fragen an die Mediathek blockieren ihren Thread, deshalb laufen sie auf einer eigenen Warteschlange.
    nonisolated private static let queue: OperationQueue = { let q = OperationQueue(); q.maxConcurrentOperationCount = 3; q.qualityOfService = .userInitiated; return q }()

    nonisolated private static func clues(_ a: PHAsset) async -> PhotoOrigin.Clues? {
        await withCheckedContinuation { (c: CheckedContinuation<PhotoOrigin.Clues?, Never>) in
            let once = Once(c)
            queue.addOperation {
                guard once.isOpen else { return }
                let special: PHAssetMediaSubtype = [.photoLive, .photoDepthEffect, .photoPanorama, .videoHighFrameRate, .videoTimelapse, .videoCinematic]
                var out = PhotoOrigin.Clues()
                out.isSpecial = !a.mediaSubtypes.intersection(special).isEmpty
                out.isVideo = a.mediaType == .video; out.width = a.pixelWidth; out.height = a.pixelHeight; out.hasPlace = a.location != nil
                out.name = PHAssetResource.assetResources(for: a).first { [.photo, .video].contains($0.type) }?.originalFilename ?? ""
                once.resume(out)
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 10) { once.resume(nil) }
        }
    }

    nonisolated private static func origin(_ a: PHAsset) async -> PhotoOrigin? {
        guard var c = await clues(a) else { return nil }
        if PhotoOrigin.needsFile(c) { c.make = await ImageLoader.shared.make(of: a) }
        return PhotoOrigin.guess(c)
    }
}

extension ImageLoader {
    /// Hersteller der Kamera laut Datei, `nil` wenn das Original nicht auf dem Gerät liegt.
    func make(of asset: PHAsset) async -> String? {
        let o = PHImageRequestOptions()
        o.isNetworkAccessAllowed = false; o.deliveryMode = .highQualityFormat; o.version = .original
        let data: Data? = await withCheckedContinuation { c in
            let once = Once(c)
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: o) { data, _, _, _ in once.resume(data) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 4) { once.resume(nil) }
        }
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        return (p[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFMake] as? String ?? ""
    }
}
