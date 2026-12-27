import AVFoundation
import CoreImage
import Photos
import SwiftUI

/// Macht aus den schönsten Bildern einer Sammlung einen fertigen Film mit Musik.
@MainActor @Observable final class FilmMaker {
    enum State: Equatable { case idle, working(Double), done(URL), failed(String) }
    private(set) var state = State.idle
    private var task: Task<Void, Never>?

    func cancel() { task?.cancel(); state = .idle }

    func start(title: String, subtitle: String, assets: [PHAsset], insights: [String: Insight], settings: ShowSettings, count: Int, music: Track) {
        task?.cancel()
        state = .working(0)
        task = Task {
            do {
                let url = try await make(title: title, subtitle: subtitle, assets: assets, insights: insights, settings: settings, count: count, music: music)
                state = .done(url)
            } catch is CancellationError { state = .idle } catch { state = .failed(error.localizedDescription) }
        }
    }

    /// Beste Bilder, gleichmäßig über die Zeit verteilt.
    static func pick(_ assets: [PHAsset], insights: [String: Insight], count: Int) -> [PHAsset] {
        let photos = assets.filter { $0.mediaType == .image && insights[$0.localIdentifier]?.isDocument != true }.sorted { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }
        guard photos.count > count, count > 0 else { return photos }
        func score(_ a: PHAsset) -> Float { (insights[a.localIdentifier]?.score ?? 0) + (a.isFavorite ? 0.7 : 0) }
        let best = (0..<count).compactMap { i in photos[(i * photos.count / count)..<((i + 1) * photos.count / count)].max { score($0) < score($1) } }
        // Zwei fast gleiche Bilder hintereinander wirken wie ein Hänger.
        var out: [PHAsset] = [], last: [Float]?
        for a in best {
            let v = VectorStore.shared.vector(a.localIdentifier)
            if let v, let last, Likeness.cosine(v, last) > 0.95 { continue }
            out.append(a); last = v ?? last
        }
        return out
    }

    private func make(title: String, subtitle: String, assets: [PHAsset], insights: [String: Insight], settings: ShowSettings, count: Int, music: Track) async throws -> URL {
        let size = CGSize(width: 1920, height: 1080)
        let folder = FileManager.default.temporaryDirectory.appending(path: "film-" + UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var pages: [URL] = []
        func render(_ slide: Slide) {
            let r = ImageRenderer(content: SlideView(slide: slide, size: size, settings: settings, isStill: true).environment(\.locale, Locale(identifier: "de_DE")))
            r.scale = 1; r.isOpaque = true
            if let data = r.uiImage?.jpegData(compressionQuality: 0.93) { let url = folder.appending(path: "\(pages.count).jpg"); if (try? data.write(to: url)) != nil { pages.append(url) } }
        }
        let chosen = Self.pick(assets, insights: insights, count: count)
        for (i, a) in chosen.enumerated() {
            try Task.checkCancellation()
            guard let image = await ImageLoader.shared.load(a, maxPixel: 1920, timeout: 15)?.image else { continue }
            if pages.isEmpty {
                let opening = Slide(content: .title(TitleCard(title: title, subtitle: subtitle, isOpening: true)), showsInfo: false)
                opening.poster = image
                render(opening)
            }
            var info = SlideInfo()
            if let d = a.creationDate { info.title = d.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "de_DE"))) }
            if let l = a.location, let name = await Places.shared.name(l, wait: 2) { info.subtitle = info.title; info.title = name }
            render(Slide(content: .photos(.hero), items: [SlideItem(asset: a, image: image, focus: insights[a.localIdentifier]?.focus, faces: insights[a.localIdentifier]?.boxes ?? [])], backdrop: await PhotoAnalyzer.backdrop(image), info: info))
            state = .working(0.4 * Double(i + 1) / Double(chosen.count))
        }
        guard pages.count > 1 else { throw NSError(domain: "Film", code: 1, userInfo: [NSLocalizedDescriptionKey: "Es ließen sich nicht genug Bilder laden."]) }
        let silent = folder.appending(path: "stumm.mp4")
        let name = title.components(separatedBy: CharacterSet.alphanumerics.union(.whitespaces).inverted).joined().trimmingCharacters(in: .whitespaces)
        let out = FileManager.default.temporaryDirectory.appending(path: (name.isEmpty ? "Schöne Momente" : name) + ".mp4")
        try await Self.write(pages, to: silent) { p in Task { @MainActor [weak self] in if case .working = self?.state { self?.state = .working(0.4 + 0.5 * p) } } }
        try await Self.addMusic([music], volume: 0.9, to: silent, out: out)
        return out
    }

    /// Sanfter Zoom, weiche Überblendungen, Ein- und Ausblenden.
    @concurrent private static func write(_ pages: [URL], to url: URL, hold: Int = 105, blend: Int = 30, gentle: Bool = false, progress: @escaping @Sendable (Double) -> Void) async throws {
        try? FileManager.default.removeItem(at: url)
        let w = 1920, h = 1080, fps = 30
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 12_000_000]])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        let context = CIContext(options: [.cacheIntermediates: false]), box = CGRect(x: 0, y: 0, width: w, height: h)
        // Nur die gerade sichtbaren Seiten liegen im Speicher.
        var near: [Int: CIImage] = [:]
        func image(_ i: Int) -> CIImage {
            if let hit = near[i] { return hit }
            near = near.filter { abs($0.key - i) <= 1 }
            let made = UIImage(contentsOfFile: pages[i].path(percentEncoded: false))?.preparingForDisplay()?.cgImage.map { CIImage(cgImage: $0) } ?? CIImage(color: .gray).cropped(to: box)
            near[i] = made
            return made
        }
        let black = CIImage(color: .black).cropped(to: box), total = pages.count * hold + blend
        func page(_ i: Int, _ frame: Int) -> CIImage {
            let t = CGFloat(frame - i * hold) / CGFloat(hold + blend), z = 1 + 0.05 * (i % 2 == 0 ? t : 1 - t)
            return image(i).transformed(by: CGAffineTransform(translationX: CGFloat(w) / 2 * (1 - z), y: CGFloat(h) / 2 * (1 - z)).scaledBy(x: z, y: z)).cropped(to: box)
        }
        for f in 0..<total {
            if Task.isCancelled { writer.cancelWriting(); throw CancellationError() }
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(4)) }
            let i = min(f / hold, pages.count - 1), into = f - i * hold
            func mix(_ a: CIImage, _ b: CIImage, _ t: CGFloat) -> CIImage { a.applyingFilter("CIDissolveTransition", parameters: ["inputTargetImage": b, "inputTime": t * t * (3 - 2 * t)]) }
            var frame = page(i, f)
            if into < blend { frame = mix(i == 0 ? black : page(i - 1, f), frame, CGFloat(into) / CGFloat(blend)) }
            if f > total - blend { frame = mix(black, frame, CGFloat(total - f) / CGFloat(blend)) }
            var made: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess, let buffer = made else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            autoreleasepool { context.render(frame, to: buffer, bounds: box, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)) }
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: CMTimeScale(fps))) else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            if gentle, f % 2 == 0 { try await Task.sleep(for: .milliseconds(ProcessInfo.processInfo.thermalState.rawValue > 0 ? 40 : 14)) }
            if f % 15 == 0 { progress(Double(f) / Double(total)) }
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }

    @concurrent private static func addMusic(_ tracks: [Track], volume: Float, to video: URL, out: URL) async throws {
        try? FileManager.default.removeItem(at: out)
        let film = AVURLAsset(url: video), length = try await film.load(.duration), mix = AVMutableComposition()
        guard let source = try await film.loadTracks(withMediaType: .video).first, let v = mix.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw CocoaError(.fileReadCorruptFile) }
        try v.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: source, at: .zero)
        let audio = AVMutableAudioMix()
        let songs = tracks.compactMap(\.url).map { AVURLAsset(url: $0) }
        if !songs.isEmpty, let a = mix.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            var at = CMTime.zero, i = 0
            while at < length, i < 500 {
                let song = songs[i % songs.count]; i += 1
                guard let t = try await song.loadTracks(withMediaType: .audio).first else { continue }
                let part = min(try await song.load(.duration), length - at); try a.insertTimeRange(CMTimeRange(start: .zero, duration: part), of: t, at: at); at = at + part
            }
            if at > .zero {
                let p = AVMutableAudioMixInputParameters(track: a), fade = CMTime(seconds: min(3, length.seconds / 3), preferredTimescale: 600)
                p.setVolumeRamp(fromStartVolume: 0, toEndVolume: volume, timeRange: CMTimeRange(start: .zero, duration: CMTime(seconds: 1, preferredTimescale: 600)))
                p.setVolumeRamp(fromStartVolume: volume, toEndVolume: 0, timeRange: CMTimeRange(start: length - fade, duration: fade))
                audio.inputParameters = [p]
            }
        }
        guard let export = AVAssetExportSession(asset: mix, presetName: AVAssetExportPresetHighestQuality) else { throw CocoaError(.fileWriteUnknown) }
        export.audioMix = audio
        try await export.export(to: out, as: .mp4)
    }

    nonisolated private static let pattern = [1, 3, 2, 1, 4, 2]
    nonisolated private static func pageCount(_ minutes: Int) -> Int { max(4, minutes * 10) }
    /// So viele Bilder braucht ein langer Film.
    nonisolated static func need(_ minutes: Int) -> Int { (0..<pageCount(minutes)).reduce(0) { $0 + pattern[$1 % pattern.count] } }

    /// Langer Film für die Zeit außerhalb der App. Entsteht komplett neben der Oberfläche, damit die Show nicht ruckelt.
    @concurrent static func long(title: String, assets: [PHAsset], insights: [String: Insight], minutes: Int, volume: Double, gentle: Bool, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "weiter-" + UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let want = pageCount(minutes)
        var rest = assets[...], pages: [URL] = []
        while pages.count < want, !rest.isEmpty {
            try Task.checkCancellation()
            let part = rest.prefix(pattern[pages.count % pattern.count]); rest = rest.dropFirst(part.count)
            var items: [(UIImage, Insight?)] = []
            for a in part { if let image = await ImageLoader.shared.load(a, maxPixel: part.count == 1 ? 1920 : 1200, timeout: 15)?.image { items.append((image, insights[a.localIdentifier])) } }
            guard !items.isEmpty else { continue }
            var place: String?
            if let l = part.compactMap(\.location).first { place = await MainActor.run { Places.shared.known(l.coordinate) } }
            let when = await ShowEngine.describe(part.compactMap(\.creationDate).sorted()), n = pages.count
            let data = autoreleasepool { page(items, title: place ?? when, subtitle: place == nil ? "" : when, seed: UInt64(n)) }
            let url = folder.appending(path: "\(n).jpg")
            if let data { try data.write(to: url); pages.append(url) }
            progress(0.4 * Double(pages.count) / Double(want))
            if gentle { try await Task.sleep(for: .milliseconds(250)) }
        }
        guard pages.count > 1 else { throw NSError(domain: "Film", code: 1, userInfo: [NSLocalizedDescriptionKey: "Es ließen sich nicht genug Bilder laden."]) }
        let silent = folder.appending(path: "stumm.mp4"), out = FileManager.default.temporaryDirectory.appending(path: "weiter-\(UUID().uuidString.prefix(8)).mp4")
        try await write(pages, to: silent, hold: 180, blend: 40, gentle: gentle) { progress(0.4 + 0.55 * $0) }
        try await addMusic(Track.allCases.shuffled(), volume: Float(volume), to: silent, out: out)
        return out
    }

    /// Zeichnet eine Collage in Full HD, ohne die Oberfläche zu brauchen.
    nonisolated static func page(_ items: [(UIImage, Insight?)], title: String, subtitle: String, seed: UInt64) -> Data? {
        let size = CGSize(width: 1920, height: 1080), format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = true
        let gap: CGFloat = items.count == 1 ? 0 : 16
        let rects = LayoutEngine.mosaic(items: items.map { LayoutItem(aspect: $0.0.size.width / max(1, $0.0.size.height), focus: $0.1?.focus) }, in: size, gap: gap, margin: gap, seed: seed)
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.93) { c in
            let g = c.cgContext, first = items[0].0
            // Weichgezeichneter Grund: stark verkleinert und wieder aufgezogen.
            let tiny = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 14), format: format).image { _ in first.draw(in: LayoutEngine.fill(aspect: first.size.width / max(1, first.size.height), cell: CGSize(width: 24, height: 14), focus: nil)) }
            g.interpolationQuality = .high; tiny.draw(in: CGRect(origin: .zero, size: size))
            UIColor(white: 0, alpha: 0.35).setFill(); g.fill(CGRect(origin: .zero, size: size))
            for ((image, insight), r) in zip(items, rects) {
                g.saveGState()
                UIBezierPath(roundedRect: r, cornerRadius: gap == 0 ? 0 : 22).addClip()
                let f = LayoutEngine.frame(aspect: image.size.width / max(1, image.size.height), cell: r.size, focus: insight?.focus, faces: insight?.boxes ?? []).rect
                image.draw(in: f.offsetBy(dx: r.minX, dy: r.minY))
                g.restoreGState()
            }
            let shade = CGGradient(colorsSpace: nil, colors: [UIColor.clear.cgColor, UIColor(white: 0, alpha: 0.72).cgColor] as CFArray, locations: nil)!
            g.drawLinearGradient(shade, start: CGPoint(x: 0, y: 760), end: CGPoint(x: 0, y: 1080), options: [])
            func font(_ s: CGFloat, _ w: UIFont.Weight) -> UIFont { let f = UIFont.systemFont(ofSize: s, weight: w); return f.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: s) } ?? f }
            (title as NSString).draw(in: CGRect(x: 80, y: subtitle.isEmpty ? 960 : 910, width: 1760, height: 70), withAttributes: [.font: font(54, .semibold), .foregroundColor: UIColor.white])
            if !subtitle.isEmpty { (subtitle as NSString).draw(in: CGRect(x: 80, y: 984, width: 1760, height: 44), withAttributes: [.font: UIFont.systemFont(ofSize: 30, weight: .medium), .foregroundColor: UIColor(white: 1, alpha: 0.85)]) }
        }
    }
}
