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
}
#endif
