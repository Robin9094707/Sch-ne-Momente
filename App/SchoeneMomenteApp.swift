import CoreLocation
import Photos
import SwiftUI

@main struct SchoeneMomenteApp: App {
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
            if new == .background { model.show.captions.cancel(); Task { await model.show.captions.gemma.unload() } }
        }
    }
}

enum Theme {
    static let gold = Color(red: 1, green: 0.78, blue: 0.5)
    static let night = [Color(red: 0.10, green: 0.07, blue: 0.14), Color(red: 0.24, green: 0.11, blue: 0.20), Color(red: 0.42, green: 0.20, blue: 0.20), Color(red: 0.06, green: 0.06, blue: 0.13)]
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            HomeView()
            if model.show.isActive || model.show.problem != nil {
                PlayerView().transition(.opacity.combined(with: .scale(scale: 1.04))).zIndex(1)
            }
        }
        .animation(.smooth(duration: 0.6), value: model.show.isActive)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            model.deviceCanvas = CGSize(width: size.width * 3, height: size.height * 3)
        }
        .task {
            model.begin()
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
        if args.contains("-render") { await model.show.renderSamples(await PhotoLibrary.all(), to: .documentsDirectory); return }
        guard let i = args.firstIndex(of: "-autostart"), args.count > i + 2 else { return }
        var s = ShowSettings()
        s.styles = [CollageStyle(rawValue: args[i + 1]) ?? .mosaic]
        s.photosPerCollage = Int(args[i + 2]) ?? 0
        s.duration = 6
        model.show.settings = s
        model.source = .all
        await model.play()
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
        let raw = PHAsset.fetchAssets(with: nil).count
        try? "Mediathek \(raw), in der App \(await PhotoLibrary.all().count)".write(to: .documentsDirectory.appending(path: "mediathek"), atomically: true, encoding: .utf8)
    }
}
#endif
