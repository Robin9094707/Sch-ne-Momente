import AVFoundation
import CoreImage
import ImageIO
import Photos
import UIKit
import Vision

enum PhotoLibrary {
    static func options(videos: Bool = false) -> PHFetchOptions {
        let o = PHFetchOptions()
        o.predicate = videos ? NSPredicate(format: "mediaType == %d OR mediaType == %d", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
            : NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        return o
    }

    static func array(_ result: PHFetchResult<PHAsset>) -> [PHAsset] {
        guard result.count > 0 else { return [] }
        return result.objects(at: IndexSet(integersIn: 0..<result.count)).filter { !$0.mediaSubtypes.contains(.photoScreenshot) }
    }

    /// Fotos und Videos, älteste zuerst.
    @concurrent static func everything() async -> [PHAsset] { array(PHAsset.fetchAssets(with: options(videos: true))) }

    @concurrent static func assets(ids: [String]) async -> [PHAsset] { array(PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)) }

    @concurrent static func album(_ id: String) async -> [PHAsset] {
        guard let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject else { return [] }
        return array(PHAsset.fetchAssets(in: album, options: options(videos: true)))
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

    func load(_ asset: PHAsset, maxPixel: CGFloat, timeout: Double = 12, network: Bool = true) async -> Result? {
        let o = PHImageRequestOptions()
        o.deliveryMode = .opportunistic
        o.resizeMode = .fast
        o.isNetworkAccessAllowed = network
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

    /// Lädt ein Video. Aus iCloud kommt dafür eine kleinere Fassung statt des Originals.
    func video(_ asset: PHAsset, timeout: Double) async -> AVAsset? {
        let o = PHVideoRequestOptions()
        o.isNetworkAccessAllowed = true
        o.deliveryMode = .mediumQualityFormat
        return await withCheckedContinuation { c in
            let once = Once(c)
            let id = manager.requestAVAsset(forVideo: asset, options: o) { video, _, _ in once.resume(video) }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [manager] in if once.isOpen { manager.cancelImageRequest(id); once.resume(nil) } }
        }
    }

    /// Der bewegte Teil eines Live-Fotos.
    func livePhoto(_ asset: PHAsset) async -> AVURLAsset? {
        guard let part = PHAssetResource.assetResources(for: asset).first(where: { $0.type == .pairedVideo }) else { return nil }
        let folder = FileManager.default.temporaryDirectory.appending(path: "live", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Nur die letzten Filmchen behalten.
        let old = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []).sorted { ((try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) > ((try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) }
        old.dropFirst(12).forEach { try? FileManager.default.removeItem(at: $0) }
        let url = folder.appending(path: UUID().uuidString + ".mov"), o = PHAssetResourceRequestOptions()
        o.isNetworkAccessAllowed = true
        let ok = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            let once = Once(c)
            PHAssetResourceManager.default().writeData(for: part, toFile: url, options: o) { once.resume($0 == nil) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 7) { once.resume(false) }
        }
        return ok ? AVURLAsset(url: url) : nil
    }

    /// Kameradaten – nur wenn das Original bereits auf dem Gerät liegt.
    func camera(of asset: PHAsset) async -> String? {
        let o = PHImageRequestOptions()
        o.isNetworkAccessAllowed = false
        o.deliveryMode = .highQualityFormat
        let data: Data? = await withCheckedContinuation { c in
            let once = Once(c)
            manager.requestImageDataAndOrientation(for: asset, options: o) { data, _, _, _ in once.resume(data) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { once.resume(nil) }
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

/// Setzt eine Continuation genau einmal fort.
final class Once<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?
    init(_ c: CheckedContinuation<T, Never>) { continuation = c }
    var isOpen: Bool { lock.withLock { continuation != nil } }
    func resume(_ value: T) { lock.withLock { defer { continuation = nil }; return continuation }?.resume(returning: value) }
}

/// Vision-Aufrufe blockieren ihren Thread. Mehrere davon gleichzeitig legen den Thread-Pool von
/// Swift Concurrency lahm – deshalb laufen sie nacheinander auf eigenen Warteschlangen.
/// Dauert etwas zu lange, geht es mit dem Ersatzwert weiter: Die Show darf nie stehen bleiben.
struct VisionQueue: Sendable {
    /// Für die laufende Show, mit Vorrang.
    static let show = VisionQueue("vision.show", .userInitiated)
    /// Für die Indexierung nebenher.
    static let index = VisionQueue("vision.index", .utility)
    private let queue: DispatchQueue
    private init(_ name: String, _ qos: DispatchQoS) { queue = DispatchQueue(label: name, qos: qos) }

    func run<T>(timeout: Double, fallback: T, _ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { c in
            let once = Once(c)
            queue.async { if once.isOpen { once.resume(autoreleasepool(invoking: work)) } }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { once.resume(fallback) }
        }
    }
}

enum PhotoAnalyzer {
    /// Gesichter bzw. Hauptmotiv, Bildqualität, Inhalt und Farbstimmung – alles auf dem Gerät.
    /// `nil`, wenn die Analyse nicht rechtzeitig fertig wurde.
    static func analyze(_ image: UIImage, id: String, on queue: VisionQueue, timeout: Double = 4) async -> Insight? {
        await queue.run(timeout: timeout, fallback: nil) { analyzeNow(image, id: id) }
    }

    private static func analyzeNow(_ image: UIImage, id: String) -> Insight? {
        guard let cg = image.cgImage else { return nil }
        var out = Insight(id: id)
        out.tone = tone(cg)
        let handler = VNImageRequestHandler(cgImage: cg, orientation: CGImagePropertyOrientation(image.imageOrientation))
        let faces = faceBoxes(handler)
        out.faces = faces.count
        out.boxes = faces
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
        if let r = aesthetics.results?.first { out.score = r.overallScore; out.isDocument = r.isUtility }
        let labels = VNClassifyImageRequest()
        try? handler.perform([labels])
        out.tags = (labels.results ?? []).filter { $0.confidence > 0.35 }.prefix(16).map(\.identifier)
        return out
    }

    /// Nur die Gesichter, für Bilder aus einer älteren Analyse.
    static func faces(_ image: UIImage) async -> [CGRect] {
        await VisionQueue.show.run(timeout: 3, fallback: []) { image.cgImage.map { faceBoxes(VNImageRequestHandler(cgImage: $0, orientation: CGImagePropertyOrientation(image.imageOrientation))) } ?? [] }
    }

    /// Stellt Menschen oder das Hauptmotiv frei – Grundlage für den Tiefeneffekt.
    static func cutout(_ image: UIImage) async -> UIImage? {
        await VisionQueue.show.run(timeout: 5, fallback: nil) {
            guard let cg = image.cgImage else { return nil }
            let handler = VNImageRequestHandler(cgImage: cg, orientation: CGImagePropertyOrientation(image.imageOrientation))
            let request = VNGenerateForegroundInstanceMaskRequest()
            try? handler.perform([request])
            guard let mask = request.results?.first, !mask.allInstances.isEmpty,
                  let buffer = try? mask.generateMaskedImage(ofInstances: mask.allInstances, from: handler, croppedToInstancesExtent: false) else { return nil }
            let ci = CIImage(cvPixelBuffer: buffer)
            return context.createCGImage(ci, from: ci.extent).map { UIImage(cgImage: $0) }
        }
    }

    /// Kleine Fotoeffekte, lokal berechnet.
    static func apply(_ effect: PhotoEffect, to image: UIImage) async -> UIImage {
        await VisionQueue.show.run(timeout: 4, fallback: image) {
            guard let cg = image.cgImage else { return image }
            let input = CIImage(cgImage: cg).oriented(CGImagePropertyOrientation(image.imageOrientation))
            let edge = max(input.extent.width, input.extent.height)
            let result: CIImage = switch effect {
            case .warm: input.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 5300, y: 8)]).applyingFilter("CIVibrance", parameters: ["inputAmount": 0.25])
            case .film: input.applyingFilter("CIPhotoEffectTransfer").applyingFilter("CIVignette", parameters: ["inputIntensity": 0.7, "inputRadius": 1.6])
            case .noir: input.applyingFilter("CIPhotoEffectNoir")
            case .matte: input.applyingFilter("CIPhotoEffectFade")
            case .glow: input.clampedToExtent().applyingFilter("CIBloom", parameters: ["inputRadius": edge / 110, "inputIntensity": 0.55])
            case .sepia: input.applyingFilter("CISepiaTone", parameters: ["inputIntensity": 0.7]).applyingFilter("CIVignette", parameters: ["inputIntensity": 0.9, "inputRadius": 1.8])
            case .cinema: input.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 7300, y: -6)]).applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.1, kCIInputSaturationKey: 0.88]).applyingFilter("CIVignette", parameters: ["inputIntensity": 0.8, "inputRadius": 2])
            case .dream: input.clampedToExtent().applyingFilter("CIBloom", parameters: ["inputRadius": edge / 60, "inputIntensity": 0.7]).applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.85, kCIInputBrightnessKey: 0.02])
            case .sunset: input.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 4700, y: 18)]).applyingFilter("CIVibrance", parameters: ["inputAmount": 0.3])
            case .pastel: input.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.78, kCIInputContrastKey: 0.92, kCIInputBrightnessKey: 0.035])
            case .silver: input.applyingFilter("CIPhotoEffectTonal").applyingFilter("CIVignette", parameters: ["inputIntensity": 0.6, "inputRadius": 1.7])
            case .crisp: input.applyingFilter("CISharpenLuminance", parameters: ["inputSharpness": 0.55]).applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.06, kCIInputSaturationKey: 1.05])
            case .lomo: input.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.35, kCIInputContrastKey: 1.12]).applyingFilter("CIVignette", parameters: ["inputIntensity": 1.3, "inputRadius": 1.6])
            case .moonlight: input.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 9000, y: 0)]).applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.7, kCIInputBrightnessKey: -0.02])
            case .polaroid: input.applyingFilter("CIPhotoEffectInstant")
            case .vivid: input.applyingFilter("CIVibrance", parameters: ["inputAmount": 0.6]).applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.05])
            }
            return context.createCGImage(result, from: input.extent).map { UIImage(cgImage: $0) } ?? image
        }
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
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.85]).applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -0.7])
        return context.createCGImage(blurred, from: ci.extent).map { UIImage(cgImage: $0) }
    }

    /// Rundes Porträt für die Personenauswahl. `hint` darf unten- oder obenliegenden Ursprung haben.
    /// Wie gut ein Porträt gelungen ist (0 bis 1), `nil` wenn es nicht genau einen Menschen gut erkennbar zeigt.
    static func faceQuality(_ image: UIImage) async -> Float? {
        await VisionQueue.show.run(timeout: 5, fallback: nil) {
            guard let cg = image.cgImage else { return nil }
            let request = VNDetectFaceCaptureQualityRequest()
            try? VNImageRequestHandler(cgImage: cg, orientation: CGImagePropertyOrientation(image.imageOrientation)).perform([request])
            func area(_ f: VNFaceObservation) -> CGFloat { f.boundingBox.width * f.boundingBox.height }
            let faces = (request.results ?? []).sorted { area($0) > area($1) }
            guard let face = faces.first, face.boundingBox.width > 0.08, faces.count == 1 || area(faces[1]) < area(face) * 0.12 else { return nil }
            // Abgewandte oder angeschnittene Gesichter taugen nicht.
            if abs(face.yaw?.doubleValue ?? 0) > 0.8 || abs(face.roll?.doubleValue ?? 0) > 0.6 { return nil }
            let b = face.boundingBox
            guard b.minX > 0.01, b.maxX < 0.99, b.minY > 0.01, b.maxY < 0.99 else { return nil }
            return face.faceCaptureQuality
        }
    }

    static func portrait(_ image: UIImage, hint: CGRect) async -> UIImage? {
        await VisionQueue.show.run(timeout: 20, fallback: nil) { portraitNow(image, hint: hint) }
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
