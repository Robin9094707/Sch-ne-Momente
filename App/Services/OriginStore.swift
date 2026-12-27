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
    func count(_ r: Realness) -> Int { known.values.count { $0.fits(r) } }

    func check() {
        guard hasLoaded, !isChecking else { return }
        isChecking = true
        Task(priority: .utility) {
            defer { isChecking = false }
            let old = Set(known.keys), all = await PhotoLibrary.everything(), open = all.filter { !old.contains($0.localIdentifier) }
            total = all.count; done = all.count - open.count
            guard !open.isEmpty else { return }
            var start = 0, told = 0
            while start < open.count {
                let part = Array(open[start..<min(start + 100, open.count)])
                let found = await Task.detached(priority: .utility) { () -> [Entry] in
                    var out: [Entry] = []
                    for a in part { out.append(Entry(id: a.localIdentifier, kind: await Self.origin(a))) }
                    try? Self.log.append(out)
                    return out
                }.value
                for e in found { known[e.id] = e.kind }
                start += part.count; done += part.count
                // Nicht nach jedem Häppchen alles neu ordnen, das kostet bei großen Mediatheken Zeit.
                if start >= 400, start >= told * 3 { told = start; onChange?() }
            }
            onChange?()
        }
    }

    nonisolated private static func origin(_ a: PHAsset) async -> PhotoOrigin {
        let s = a.mediaSubtypes
        var c = PhotoOrigin.Clues(isSpecial: !s.intersection([.photoLive, .photoDepthEffect, .photoPanorama, .videoHighFrameRate, .videoTimelapse, .videoCinematic]).isEmpty, isVideo: a.mediaType == .video, width: a.pixelWidth, height: a.pixelHeight, hasPlace: a.location != nil)
        c.name = PHAssetResource.assetResources(for: a).first { [.photo, .video].contains($0.type) }?.originalFilename ?? ""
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
