import AVFoundation
import CoreLocation
import Photos
import SwiftUI

@main struct SchoeneMomenteApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .background { ExternalDisplayRegistrar().ignoresSafeArea() }
                .preferredColorScheme(.dark)
                .tint(Theme.gold)
                .environment(\.locale, Locale(identifier: "de_DE"))
        }
        .onChange(of: phase) { _, new in
            // GPU-Arbeit im Hintergrund ist auf iOS nicht erlaubt.
            if new == .background { model.enteredBackground() }
            if new == .active { model.becameActive() }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            switch model.access {
            case .authorized, .limited: MainView()
            default: WelcomeView()
            }
            if (model.show.isActive && !(model.isRemoteHidden && model.tv != nil)) || model.show.problem != nil {
                PlayerView().transition(.opacity.combined(with: .scale(scale: 1.04))).zIndex(1)
            }
        }
        .animation(.smooth(duration: 0.6), value: model.show.isActive)
        .animation(.smooth(duration: 0.5), value: model.isRemoteHidden)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            model.deviceCanvas = CGSize(width: size.width * 3, height: size.height * 3)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in model.show.trimMemory() }
        .task {
            await model.begin()
            #if DEBUG
            await DebugLaunch.run(model)
            #endif
        }
    }
}

#if DEBUG
/// Startparameter für automatische Bildschirmfotos im CI-Simulator.
enum DebugLaunch {
    @MainActor static func run(_ model: AppModel) async {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-seed") { await seed() }
        if args.contains("-render") { await model.show.renderSamples(await PhotoLibrary.everything().filter { $0.mediaType == .image }, to: .documentsDirectory); return }
        if let i = args.firstIndex(of: "-tab"), args.count > i + 1 { model.tab = ["people": .people, "discover": .discover, "settings": .settings, "search": .search][args[i + 1]] ?? .today }
        if args.contains("-warten") {
            for _ in 0..<240 where model.index.state != .done { if case .failed = model.index.state { break }; try? await Task.sleep(for: .seconds(0.5)) }
            let i = model.index, tags = Set(i.insights.values.flatMap(\.tags)).sorted()
            try? "Index \(i.state) \(i.done)/\(i.total), \(i.insights.count) Fotos, Videos \(i.clips.mapValues { $0.map { "\($0.start)+\($0.length)" } }.values), Merkmale \(tags)".write(to: .documentsDirectory.appending(path: "index"), atomically: true, encoding: .utf8)
        }
        if args.contains("-fernseher") { model.tv = CGSize(width: 1920, height: 1080) }
        if args.contains("-film") {
            model.film.start(title: "Testfilm", subtitle: "2019 – 2021", assets: await PhotoLibrary.everything(), insights: model.index.insights, settings: ShowSettings(), count: 3, music: .goldenestunde)
            for _ in 0..<400 { if case .working = model.film.state { try? await Task.sleep(for: .seconds(0.5)) } else { break } }
            var text = "\(model.film.state)"
            if case .done(let url) = model.film.state {
                try? FileManager.default.copyItem(at: url, to: .documentsDirectory.appending(path: "film.mp4"))
                let a = AVURLAsset(url: url)
                text = "Film \((try? await a.load(.duration).seconds) ?? 0) s, \((try? await a.loadTracks(withMediaType: .video).count) ?? 0) Bild, \((try? await a.loadTracks(withMediaType: .audio).count) ?? 0) Ton"
            }
            try? text.write(to: .documentsDirectory.appending(path: "filmtext"), atomically: true, encoding: .utf8)
            return
        }
        guard let i = args.firstIndex(of: "-autostart"), args.count > i + 2 else { return }
        var s = ShowSettings()
        s.styles = [CollageStyle(rawValue: args[i + 1]) ?? .mosaic]
        s.photosPerCollage = Int(args[i + 2]) ?? 0
        s.duration = 6; s.videos = .off; s.mapFlights = .off; s.specialFrequency = .off
        model.show.settings = s
        if ["place", "clip"].contains(args[i + 1]) { await model.show.present(args[i + 1]); return }
        await model.play(.all, title: "Alle Momente")
    }

    /// Kurzer Film mit wandernden Farben, um die Suche nach Video-Highlights zu prüfen.
    private static func film() async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "test.mov"), size = CGSize(width: 640, height: 360)
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 640, AVVideoHeightKey: 360])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 640, kCVPixelBufferHeightKey as String: 360])
        writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)
        for f in 0..<240 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            var made: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &made)
            guard let b = made else { continue }
            CVPixelBufferLockBaseAddress(b, [])
            if let c = CGContext(data: CVPixelBufferGetBaseAddress(b), width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                c.setFillColor(UIColor(hue: CGFloat(f) / 400, saturation: 0.6, brightness: 0.7, alpha: 1).cgColor); c.fill(CGRect(origin: .zero, size: size))
                c.setFillColor(UIColor.white.cgColor); c.fillEllipse(in: CGRect(x: CGFloat(f) * 2, y: 130 + sin(CGFloat(f) / 12) * 80, width: 90, height: 90))
            }
            CVPixelBufferUnlockBaseAddress(b, [])
            adaptor.append(b, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: 30))
        }
        input.markAsFinished(); await writer.finishWriting()
        return url
    }

    /// Legt gezeichnete Testfotos mit verschiedenen Formaten, Tagen und Orten an.
    private static func seed() async {
        let sizes = [CGSize(width: 1600, height: 1200), CGSize(width: 1200, height: 1600), CGSize(width: 1500, height: 1500), CGSize(width: 1920, height: 1080), CGSize(width: 1080, height: 1920)]
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        for i in 0..<20 {
            let size = sizes[i % sizes.count], hue = CGFloat(i) / 20
            let image = UIGraphicsImageRenderer(size: size, format: format).image { c in
                let colors = [UIColor(hue: hue, saturation: 0.55, brightness: 0.95, alpha: 1).cgColor, UIColor(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.6, brightness: 0.45, alpha: 1).cgColor]
                c.cgContext.drawLinearGradient(CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil)!, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
                UIColor(white: 1, alpha: 0.85).setFill()
                UIBezierPath(ovalIn: CGRect(x: size.width * 0.55, y: size.height * 0.15, width: 220, height: 220)).fill()
                for k in 0..<3 {
                    UIColor(hue: (hue + 0.2).truncatingRemainder(dividingBy: 1), saturation: 0.5, brightness: 0.4 - CGFloat(k) * 0.12, alpha: 1).setFill()
                    let hill = UIBezierPath(); hill.move(to: CGPoint(x: 0, y: size.height))
                    for x in stride(from: 0, through: size.width, by: 20) {
                        hill.addLine(to: CGPoint(x: x, y: size.height * (0.6 + CGFloat(k) * 0.12) + sin(x / 170 + CGFloat(k * 2 + i)) * 70))
                    }
                    hill.addLine(to: CGPoint(x: size.width, y: size.height)); hill.fill()
                }
            }
            try? await PHPhotoLibrary.shared().performChanges {
                let r = PHAssetChangeRequest.creationRequestForAsset(from: image)
                r.creationDate = Date(timeIntervalSince1970: 1_560_000_000 + Double(i / 7) * 40_000_000 + Double(i % 7) * 900)
                r.location = [CLLocation(latitude: 48.137, longitude: 11.575), CLLocation(latitude: 41.387, longitude: 2.17), CLLocation(latitude: 53.55, longitude: 9.99)][i / 7]
            }
        }
        if let url = try? await film() {
            try? await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)?.creationDate = Date(timeIntervalSince1970: 1_600_000_000) }
        }
        let raw = PHAsset.fetchAssets(with: nil).count
        try? "Mediathek \(raw), in der App \(await PhotoLibrary.everything().count)".write(to: .documentsDirectory.appending(path: "mediathek"), atomically: true, encoding: .utf8)
    }
}
#endif
