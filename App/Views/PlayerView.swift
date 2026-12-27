import Photos
import SwiftUI

struct PlayerView: View {
    @Environment(AppModel.self) private var model
    @State private var controls = true
    @State private var hideTask: Task<Void, Never>?
    @State private var showSettings = false
    @State private var isDimmed = false
    @State private var brightness: CGFloat?
    @State private var toast: String?

    private var show: ShowEngine { model.show }
    private var onTV: Bool { model.tv != nil }

    var body: some View {
        ZStack {
            if onTV { remote } else { StageView(show: show) }
            if show.current == nil, show.problem == nil {
                VStack(spacing: 14) {
                    ProgressView().controlSize(.large)
                    Text("Deine Momente werden zusammengestellt …").font(.callout).opacity(0.8)
                }
                .padding(28).glassEffect(.regular, in: .rect(cornerRadius: 28))
            }
            if let problem = show.problem {
                VStack(spacing: 16) {
                    Text(problem).multilineTextAlignment(.center)
                    Button { close() } label: { Text("Schließen").foregroundStyle(.black) }.buttonStyle(.glassProminent)
                }
                .padding(28).glassEffect(.regular, in: .rect(cornerRadius: 28)).padding(32)
            }
            if controls || onTV { overlay.transition(.opacity) }
            if isDimmed {
                Color.black.ignoresSafeArea().onTapGesture { dim(false) }
                    .accessibilityLabel("Bildschirm wieder einschalten")
            }
        }
        .contentShape(.rect)
        .onTapGesture { if !onTV { toggleControls() } }
        .gesture(DragGesture(minimumDistance: 40).onEnded { v in
            if v.translation.width < -60 { show.next() } else if v.translation.width > 60 { show.previous() }
        })
        .statusBarHidden(!controls || isDimmed)
        .persistentSystemOverlays(controls ? .automatic : .hidden)
        .sheet(isPresented: $showSettings) { SettingsView(isSheet: true) }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true; scheduleHide() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; dim(false) }
        .onChange(of: onTV) { controls = true; if !onTV { dim(false) }; scheduleHide() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in dim(false) }
    }

    // MARK: Fernbedienung bei verbundenem Fernseher

    private var remote: some View {
        ZStack {
            AmbientBackground()
            GeometryReader { geo in
                let tv = model.tv ?? CGSize(width: 16, height: 9)
                let w = min(geo.size.width - 40, (geo.size.height * 0.5) * tv.width / tv.height)
                VStack(spacing: 18) {
                    StageView(show: show, isPreview: true)
                        .frame(width: w, height: w * tv.height / tv.width)
                        .clipShape(.rect(cornerRadius: 24, style: .continuous))
                        .shadow(color: .black.opacity(0.5), radius: 30, y: 14)
                    if let info = show.current?.info {
                        VStack(spacing: 4) {
                            Text(show.current?.caption?.title ?? info.title).font(.system(.title2, design: .serif, weight: .semibold))
                            Text(info.subtitle).font(.subheadline).opacity(0.7)
                        }
                        .multilineTextAlignment(.center)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height * 0.82)
            }
        }
    }

    private var overlay: some View {
        VStack {
            HStack {
                Button { close() } label: { Image(systemName: "xmark").frame(width: 28, height: 28) }
                    .accessibilityLabel("Beenden")
                Spacer()
                if let tv = model.tv {
                    Label("Fernseher · \(Int(tv.width)) × \(Int(tv.height))", systemImage: "airplay.video")
                        .font(.footnote.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 9).glassEffect()
                }
                Spacer()
                Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3").frame(width: 28, height: 28) }
                    .accessibilityLabel("Einstellungen")
            }
            Spacer()
            if let toast { Text(toast).font(.callout).padding(.horizontal, 18).padding(.vertical, 10).glassEffect().transition(.opacity) }
            if let track = show.music.title {
                Label(track, systemImage: "music.note").font(.footnote).padding(.horizontal, 14).padding(.vertical, 8).glassEffect()
            }
            GlassEffectContainer(spacing: 14) {
                HStack(spacing: 14) {
                    if onTV { round("moon.fill", "Dieses Display abdunkeln") { dim(true) } }
                    round("backward.fill", "Vorherige Collage") { show.previous() }
                    round(show.isPaused ? "play.fill" : "pause.fill", show.isPaused ? "Weiter" : "Pause", big: true) { show.togglePause() }
                    round("forward.fill", "Nächste Collage") { show.next() }
                    more
                }
            }
        }
        .buttonStyle(.glass)
        .padding(.horizontal, 20).padding(.vertical, 12)
    }

    private var more: some View {
        Menu {
            Button("Collage sichern", systemImage: "square.and.arrow.down") { Task { await save() } }
            Button("Zu den Favoriten", systemImage: "heart") { Task { await favorite() } }
            Button("Nicht mehr zeigen", systemImage: "eye.slash") { show.hideCurrent(); flash("Diese Bilder kommen nicht wieder") }
            Divider()
            Button("Nächster Moment", systemImage: "forward.end") { show.skipMoment() }
            Button("Anderes Musikstück", systemImage: "music.note") { show.music.skip() }
            Menu("Ausschalttimer", systemImage: "moon.zzz") {
                ForEach([15, 30, 60, 90, 120], id: \.self) { m in Button("\(m) Minuten") { show.setTimer(minutes: m); flash("Endet in \(m) Minuten") } }
                if show.endsAt != nil { Button("Timer aus", role: .destructive) { show.setTimer(minutes: nil) } }
            }
        } label: { Image(systemName: "ellipsis").font(.body).frame(width: 28, height: 32) }
        .buttonBorderShape(.circle).accessibilityLabel("Mehr")
    }

    private func flash(_ text: String) {
        withAnimation { toast = text }
        Task { try? await Task.sleep(for: .seconds(2)); withAnimation { if toast == text { toast = nil } } }
    }

    private func favorite() async {
        guard let slide = show.current else { return }
        let assets = slide.items.isEmpty ? await PhotoLibrary.assets(ids: slide.assetIDs) : slide.items.map(\.asset)
        guard !assets.isEmpty else { return }
        let ok = (try? await PHPhotoLibrary.shared().performChanges { for a in assets { PHAssetChangeRequest(for: a).isFavorite = true } }) != nil
        flash(ok ? "Als Favorit gemerkt" : "Das hat nicht geklappt")
    }

    private func round(_ symbol: String, _ label: String, big: Bool = false, action: @escaping () -> Void) -> some View {
        Button { action(); scheduleHide() } label: {
            Image(systemName: symbol).font(big ? .title2 : .body).contentTransition(.symbolEffect(.replace))
                .frame(width: big ? 44 : 28, height: big ? 44 : 32)
        }
        .buttonBorderShape(.circle)
        .accessibilityLabel(label)
    }

    private func toggleControls() {
        withAnimation(.smooth(duration: 0.35)) { controls.toggle() }
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        guard controls, !onTV else { return }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, !showSettings else { return }
            withAnimation(.smooth(duration: 0.6)) { controls = false }
        }
    }

    /// Der Fernseher läuft weiter, das iPhone wird schwarz und spart Akku.
    private func dim(_ on: Bool) {
        let screen = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.session.role == .windowApplication }?.screen
        if on { brightness = screen?.brightness; screen?.brightness = 0 } else if let b = brightness { screen?.brightness = b; brightness = nil }
        withAnimation { isDimmed = on }
    }

    private func close() { show.stop(); show.dismissProblem() }

    private func save() async {
        guard let slide = show.current, slide.style != nil else { flash("Hier gibt es keine Collage zum Sichern"); return }
        let renderer = ImageRenderer(content: SlideView(slide: slide, size: CGSize(width: 1920, height: 1080), settings: show.settings, isStill: true).environment(\.locale, Locale(identifier: "de_DE")))
        renderer.scale = 2
        guard let image = renderer.uiImage else { return }
        let ok = (try? await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.creationRequestForAsset(from: image) }) != nil
        flash(ok ? "In Fotos gesichert" : "Sichern nicht möglich")
    }
}
