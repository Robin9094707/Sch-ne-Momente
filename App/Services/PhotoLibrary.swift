import CoreImage
import ImageIO
import Photos
import UIKit
import Vision

enum PhotoLibrary {
    static func options() -> PHFetchOptions {
        let o = PHFetchOptions()
        o.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        return o
    }

    static func array(_ result: PHFetchResult<PHAsset>) -> [PHAsset] {
        guard result.count > 0 else { return [] }
        return result.objects(at: IndexSet(integersIn: 0..<result.count)).filter { !$0.mediaSubtypes.contains(.photoScreenshot) }
    }

    @concurrent static func all() async -> [PHAsset] { array(PHAsset.fetchAssets(with: options())) }

    @concurrent static func favorites() async -> [PHAsset] {
        array(PHAsset.fetchAssets(with: options())).filter(\.isFavorite)
    }

    @concurrent static func assets(ids: [String]) async -> [PHAsset] {
        array(PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)).filter { $0.mediaType == .image }
    }

    @concurrent static func album(_ id: String) async -> [PHAsset] {
        guard let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject else { return [] }
        return array(PHAsset.fetchAssets(in: album, options: options()))
    }

    struct Album: Identifiable, Hashable { let id: String; let title: String; let count: Int }

    @concurrent static func albums() async -> [Album] {
        var out: [Album] = []
        for type in [PHAssetCollectionType.album, .smartAlbum] {
            PHAssetCollection.fetchAssetCollections(with: type, subtype: .any, options: nil).enumerateObjects { c, _, _ in
                let n = PHAsset.fetchAssets(in: c, options: options()).count
                if n > 0, let title = c.localizedTitle { out.append(Album(id: c.localIdentifier, title: title, count: n)) }
            }
        }
        return out.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}

/// Lädt Bilder in genau der benötigten Größe. iCloud liefert so nur eine passende Vorschau statt
/// des Originals – dadurch startet die Show sofort und spart Daten.
final class ImageLoader: @unchecked Sendable {
    static let shared = ImageLoader()
    private let manager = PHImageManager()

    struct Result { let image: UIImage; let isFull: Bool }

    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Result?, Never>?
        private var best: UIImage?
        private var request: PHImageRequestID?
        init(_ c: CheckedContinuation<Result?, Never>) { continuation = c }
        func keep(_ image: UIImage) { lock.withLock { best = image } }
        func remember(_ id: PHImageRequestID) { lock.withLock { request = id } }
        /// Liefert die ID der noch laufenden Anfrage, falls vorzeitig beendet wurde.
        @discardableResult func finish(_ image: UIImage?) -> PHImageRequestID? {
            let (c, fallback, id) = lock.withLock { () -> (CheckedContinuation<Result?, Never>?, UIImage?, PHImageRequestID?) in
                defer { continuation = nil }
                return (continuation, best, request)
            }
            guard let c else { return nil }
            if let image { c.resume(returning: Result(image: image, isFull: true)) }
            else { c.resume(returning: fallback.map { Result(image: $0, isFull: false) }) }
            return id
        }
    }

    func load(_ asset: PHAsset, maxPixel: CGFloat, timeout: Double = 12) async -> Result? {
        let o = PHImageRequestOptions()
        o.deliveryMode = .opportunistic
        o.resizeMode = .fast
        o.isNetworkAccessAllowed = true
        let result: Result? = await withCheckedContinuation { c in
            let box = Box(c)
            let id = manager.requestImage(for: asset, targetSize: CGSize(width: maxPixel, height: maxPixel), contentMode: .aspectFit, options: o) { image, info in
                if info?[PHImageResultIsDegradedKey] as? Bool == true, let image { box.keep(image) } else { box.finish(image) }
            }
            box.remember(id)
            Task { [manager] in
                try? await Task.sleep(for: .seconds(timeout))
                if let open = box.finish(nil) { manager.cancelImageRequest(open) }
            }
        }
        guard let result else { return nil }
        return Result(image: await result.image.byPreparingForDisplay() ?? result.image, isFull: result.isFull)
    }

    /// Kameradaten – nur wenn das Original bereits auf dem Gerät liegt.
    func camera(of asset: PHAsset) async -> String? {
        let o = PHImageRequestOptions()
        o.isNetworkAccessAllowed = false
        o.deliveryMode = .highQualityFormat
        let data: Data? = await withCheckedContinuation { c in
            let once = NSLock(); nonisolated(unsafe) var done = false
            manager.requestImageDataAndOrientation(for: asset, options: o) { data, _, _, _ in
                once.lock(); defer { once.unlock() }
                if !done { done = true; c.resume(returning: data) }
            }
        }
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        let exif = p[kCGImagePropertyExifDictionary] as? [CFString: Any], tiff = p[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        var parts: [String] = []
        if let model = tiff?[kCGImagePropertyTIFFModel] as? String { parts.append(model) }
        if let mm = (exif?[kCGImagePropertyExifFocalLenIn35mmFilm] ?? exif?[kCGImagePropertyExifFocalLength]) as? Double { parts.append("\(Int(mm.rounded())) mm") }
        if let f = exif?[kCGImagePropertyExifFNumber] as? Double { parts.append("ƒ/" + f.formatted(.number.precision(.fractionLength(0...1)))) }
        return parts.count > 1 ? parts.joined(separator: "  ·  ") : nil
    }
}

struct PhotoAnalysis: Sendable {
    var focus: CGRect?
    var score: Float = 0
    var isUtility = false
    var tone = Tone()
}

/// Vision-Aufrufe blockieren ihren Thread. Mehrere davon gleichzeitig legen den Thread-Pool von
/// Swift Concurrency lahm – deshalb laufen sie nacheinander auf einer eigenen Warteschlange.
/// Dauert etwas zu lange, geht es mit dem Ersatzwert weiter: Die Show darf nie stehen bleiben.
enum VisionQueue {
    private static let queue = DispatchQueue(label: "vision", qos: .userInitiated)

    private final class Once<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T, Never>?
        init(_ c: CheckedContinuation<T, Never>) { continuation = c }
        var isOpen: Bool { lock.withLock { continuation != nil } }
        func resume(_ value: T) { lock.withLock { defer { continuation = nil }; return continuation }?.resume(returning: value) }
    }

    static func run<T>(timeout: Double, fallback: T, _ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { c in
            let once = Once(c)
            queue.async { if once.isOpen { once.resume(autoreleasepool(invoking: work)) } }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { once.resume(fallback) }
        }
    }
}

enum PhotoAnalyzer {
    /// Gesichter bzw. Hauptmotiv, Bildqualität und Farbstimmung – alles auf dem Gerät.
    static func analyze(_ image: UIImage) async -> PhotoAnalysis {
        await VisionQueue.run(timeout: 4, fallback: PhotoAnalysis()) { analyzeNow(image) }
    }

    private static func analyzeNow(_ image: UIImage) -> PhotoAnalysis {
        var out = PhotoAnalysis()
        guard let cg = image.cgImage else { return out }
        out.tone = tone(cg)
        let handler = VNImageRequestHandler(cgImage: cg, orientation: CGImagePropertyOrientation(image.imageOrientation))
        let faces = faceBoxes(handler)
        if let first = faces.first {
            // Kleine Gesichter im Hintergrund ignorieren, Haar und Kinn mitnehmen.
            let limit = first.width * first.height * 0.15
            let union = faces.filter { $0.width * $0.height >= limit }.dropFirst().reduce(first) { $0.union($1) }
            out.focus = union.insetBy(dx: -first.width * 0.25, dy: -first.height * 0.4).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        } else {
            let saliency = VNGenerateAttentionBasedSaliencyImageRequest()
            try? handler.perform([saliency])
            if let box = saliency.results?.first?.salientObjects?.first?.boundingBox { out.focus = box.flipped }
        }
        let aesthetics = VNCalculateImageAestheticsScoresRequest()
        try? handler.perform([aesthetics])
        if let r = aesthetics.results?.first { out.score = r.overallScore; out.isUtility = r.isUtility }
        return out
    }

    /// Größtes Gesicht zuerst, Ursprung oben links.
    static func faceBoxes(_ handler: VNImageRequestHandler) -> [CGRect] {
        let request = VNDetectFaceRectanglesRequest()
        try? handler.perform([request])
        return (request.results ?? []).map(\.boundingBox.flipped).sorted { $0.width * $0.height > $1.width * $1.height }
    }

    private static func tone(_ cg: CGImage) -> Tone {
        var px = [UInt8](repeating: 0, count: 4)
        guard let c = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return Tone() }
        c.interpolationQuality = .medium
        c.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Tone(red: Double(px[0]) / 255, green: Double(px[1]) / 255, blue: Double(px[2]) / 255)
    }

    private static let context = CIContext()

    /// Winzige, weichgezeichnete Fassung für den Hintergrund – kostet beim Anzeigen fast nichts.
    @concurrent static func backdrop(_ image: UIImage) async -> UIImage? {
        guard let small = await image.byPreparingThumbnail(ofSize: CGSize(width: 160, height: 160 * image.size.height / max(image.size.width, 1))),
              let cg = small.cgImage else { return nil }
        let ci = CIImage(cgImage: cg)
        let blurred = ci.clampedToExtent().applyingGaussianBlur(sigma: 14).cropped(to: ci.extent)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.1, kCIInputBrightnessKey: -0.12])
        return context.createCGImage(blurred, from: ci.extent).map { UIImage(cgImage: $0) }
    }

    /// Rundes Porträt für die Personenauswahl. `hint` darf unten- oder obenliegenden Ursprung haben.
    static func portrait(_ image: UIImage, hint: CGRect) async -> UIImage? {
        await VisionQueue.run(timeout: 20, fallback: nil) { portraitNow(image, hint: hint) }
    }

    private static func portraitNow(_ image: UIImage, hint: CGRect) -> UIImage? {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let upright = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in image.draw(at: .zero) }
        guard let cg = upright.cgImage else { return nil }
        let faces = faceBoxes(VNImageRequestHandler(cgImage: cg))
        func overlap(_ a: CGRect) -> CGFloat {
            [hint, hint.flipped].map { h in let i = a.intersection(h); return i.isNull ? 0 : i.width * i.height }.max()!
        }
        let match = faces.max { overlap($0) < overlap($1) }.flatMap { overlap($0) > 0 ? $0 : nil }
        guard let box = match ?? (hint.isEmpty ? faces.first : hint.flipped) else { return upright }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let side = min(max(box.width * w, box.height * h) * 1.9, min(w, h))
        let x = min(max(0, box.midX * w - side / 2), w - side), y = min(max(0, box.midY * h - side / 2), h - side)
        return cg.cropping(to: CGRect(x: x, y: y, width: side, height: side)).map { UIImage(cgImage: $0) }
    }
}

extension CGRect {
    var flipped: CGRect { CGRect(x: minX, y: 1 - maxY, width: width, height: height) }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
