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
        return (0..<count).compactMap { i in photos[(i * photos.count / count)..<((i + 1) * photos.count / count)].max { score($0) < score($1) } }
    }

    private func make(title: String, subtitle: String, assets: [PHAsset], insights: [String: Insight], settings: ShowSettings, count: Int, music: Track) async throws -> URL {
        let size = CGSize(width: 1920, height: 1080)
        var pages: [CGImage] = []
        func render(_ slide: Slide) {
            let r = ImageRenderer(content: SlideView(slide: slide, size: size, settings: settings, isStill: true).environment(\.locale, Locale(identifier: "de_DE")))
            r.scale = 1; r.isOpaque = true
            if let cg = r.cgImage { pages.append(cg) }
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
            render(Slide(content: .photos(.hero), items: [SlideItem(asset: a, image: image, focus: insights[a.localIdentifier]?.focus)], backdrop: await PhotoAnalyzer.backdrop(image), info: info))
            state = .working(0.4 * Double(i + 1) / Double(chosen.count))
        }
        guard pages.count > 1 else { throw NSError(domain: "Film", code: 1, userInfo: [NSLocalizedDescriptionKey: "Es ließen sich nicht genug Bilder laden."]) }
        let silent = FileManager.default.temporaryDirectory.appending(path: "film-stumm.mp4")
        let name = title.components(separatedBy: CharacterSet.alphanumerics.union(.whitespaces).inverted).joined().trimmingCharacters(in: .whitespaces)
        let out = FileManager.default.temporaryDirectory.appending(path: (name.isEmpty ? "Schöne Momente" : name) + ".mp4")
        try await Self.write(pages, to: silent) { p in Task { @MainActor [weak self] in if case .working = self?.state { self?.state = .working(0.4 + 0.5 * p) } } }
        try await Self.addMusic(music, to: silent, out: out)
        try? FileManager.default.removeItem(at: silent)
        return out
    }

    /// Sanfter Zoom, weiche Überblendungen, Ein- und Ausblenden.
    @concurrent private static func write(_ pages: [CGImage], to url: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        try? FileManager.default.removeItem(at: url)
        let w = 1920, h = 1080, fps = 30, hold = 105, blend = 30
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 12_000_000]])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        let context = CIContext(options: [.cacheIntermediates: false]), box = CGRect(x: 0, y: 0, width: w, height: h), images = pages.map { CIImage(cgImage: $0) }
        let black = CIImage(color: .black).cropped(to: box), total = images.count * hold + blend
        func page(_ i: Int, _ frame: Int) -> CIImage {
            let t = CGFloat(frame - i * hold) / CGFloat(hold + blend), z = 1 + 0.05 * (i % 2 == 0 ? t : 1 - t)
            return images[i].transformed(by: CGAffineTransform(translationX: CGFloat(w) / 2 * (1 - z), y: CGFloat(h) / 2 * (1 - z)).scaledBy(x: z, y: z)).cropped(to: box)
        }
        for f in 0..<total {
            if Task.isCancelled { writer.cancelWriting(); throw CancellationError() }
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(4)) }
            let i = min(f / hold, images.count - 1), into = f - i * hold
            func mix(_ a: CIImage, _ b: CIImage, _ t: CGFloat) -> CIImage { a.applyingFilter("CIDissolveTransition", parameters: ["inputTargetImage": b, "inputTime": t * t * (3 - 2 * t)]) }
            var image = page(i, f)
            if into < blend { image = mix(i == 0 ? black : page(i - 1, f), image, CGFloat(into) / CGFloat(blend)) }
            if f > total - blend { image = mix(black, image, CGFloat(total - f) / CGFloat(blend)) }
            var made: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess, let buffer = made else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            autoreleasepool { context.render(image, to: buffer, bounds: box, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)) }
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: CMTimeScale(fps))) else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            if f % 15 == 0 { progress(Double(f) / Double(total)) }
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }

    @concurrent private static func addMusic(_ track: Track, to video: URL, out: URL) async throws {
        try? FileManager.default.removeItem(at: out)
        let film = AVURLAsset(url: video), length = try await film.load(.duration), mix = AVMutableComposition()
        guard let source = try await film.loadTracks(withMediaType: .video).first, let v = mix.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw CocoaError(.fileReadCorruptFile) }
        try v.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: source, at: .zero)
        let audio = AVMutableAudioMix()
        if let url = track.url, let a = mix.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let song = AVURLAsset(url: url), songLength = try await song.load(.duration)
            if let t = try await song.loadTracks(withMediaType: .audio).first {
                var at = CMTime.zero
                while at < length { let part = min(songLength, length - at); try a.insertTimeRange(CMTimeRange(start: .zero, duration: part), of: t, at: at); at = at + part }
                let p = AVMutableAudioMixInputParameters(track: a), fade = CMTime(seconds: min(3, length.seconds / 3), preferredTimescale: 600)
                p.setVolumeRamp(fromStartVolume: 0, toEndVolume: 0.9, timeRange: CMTimeRange(start: .zero, duration: CMTime(seconds: 1, preferredTimescale: 600)))
                p.setVolumeRamp(fromStartVolume: 0.9, toEndVolume: 0, timeRange: CMTimeRange(start: length - fade, duration: fade))
                audio.inputParameters = [p]
            }
        }
        guard let export = AVAssetExportSession(asset: mix, presetName: AVAssetExportPresetHighestQuality) else { throw CocoaError(.fileWriteUnknown) }
        export.audioMix = audio
        try await export.export(to: out, as: .mp4)
    }
}
