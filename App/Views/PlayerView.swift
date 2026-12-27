import Photos
import SwiftUI

struct PlayerView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if model.tv != nil { RemoteView() } else { DevicePlayer() }
    }
}

// MARK: Gemeinsame Bausteine

/// Aktionen, die es auf dem Gerät und in der Fernbedienung gibt.
@MainActor private enum PlayerActions {
    static func save(_ show: ShowEngine) async -> String {
        guard let slide = show.current, !slide.items.isEmpty, slide.style != nil else { return "Hier gibt es keine Collage zum Sichern" }
        let renderer = ImageRenderer(content: SlideView(slide: slide, size: CGSize(width: 1920, height: 1080), settings: show.live, isStill: true).environment(\.locale, Locale(identifier: "de_DE")))
        renderer.scale = 2
        guard let image = renderer.uiImage else { return "Sichern nicht möglich" }
        let ok = (try? await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.creationRequestForAsset(from: image) }) != nil
        return ok ? "In Fotos gesichert" : "Sichern nicht möglich"
    }

    static func favorite(_ show: ShowEngine) async -> String {
        guard let slide = show.current else { return "" }
        let assets = slide.items.map(\.asset)
        guard !assets.isEmpty else { return "Hier ist kein Bild zu sehen" }
        let ok = (try? await PHPhotoLibrary.shared().performChanges { for a in assets { PHAssetChangeRequest(for: a).isFavorite = true } }) != nil
        return ok ? "Als Favorit gemerkt" : "Das hat nicht geklappt"
    }
}

private struct MoreMenu: View {
    @Environment(AppModel.self) private var model
    let show: ShowEngine
    var onScreen: [Person] = []
    @Binding var showFaces: Bool
    let flash: (String) -> Void
    var body: some View {
        Button("Collage sichern", systemImage: "square.and.arrow.down") { Task { flash(await PlayerActions.save(show)) } }
        Button("Zu den Favoriten", systemImage: "heart") { Task { flash(await PlayerActions.favorite(show)) } }
        Button("Nicht mehr zeigen", systemImage: "eye.slash") { show.hideCurrent(); flash("Diese Bilder kommen nicht wieder") }
        Button("Gesicht ausblenden oder zurückholen", systemImage: "person.crop.circle.badge.questionmark") { showFaces = true }
        if !onScreen.isEmpty {
            Menu("Person nie zeigen", systemImage: "person.slash.fill") {
                ForEach(onScreen) { p in Button(p.name ?? "Unbenannt, auf \(p.count.formatted()) Bildern", role: .destructive) { model.people.setHidden(p, true); flash("\(p.name ?? "Diese Person") wird nicht mehr gezeigt") } }
            }
        }
        Divider()
        Button("Nächster Moment", systemImage: "forward.end") { show.skipMoment() }
        Button("Anderes Musikstück", systemImage: "music.note") { show.music.skip() }
        ProgramMenu(show: show)
        Menu("Ausschalttimer", systemImage: "moon.zzz") {
            ForEach([15, 30, 60, 90, 120], id: \.self) { m in Button("\(m) Minuten") { show.setTimer(minutes: m); flash("Endet in \(m) Minuten") } }
            if show.endsAt != nil { Button("Timer aus", role: .destructive) { show.setTimer(minutes: nil) } }
        }
    }
}

struct ProgramMenu: View {
    let show: ShowEngine
    var body: some View {
        Picker(selection: Binding(get: { show.program }, set: { show.program = $0 })) {
            Label("Eigene Einstellungen", systemImage: "slider.horizontal.3").tag(Program?.none)
            ForEach(Program.allCases) { Label($0.title, systemImage: $0.symbol).tag(Program?.some($0)) }
        } label: { Label("Stimmung des Abends", systemImage: "theatermasks") }
        .pickerStyle(.menu)
    }
}

/// Die schönsten Schalter für das Fernsehbild, ohne die Fernbedienung zu verlassen.
private struct ScreenMenu: View {
    @Bindable var show: ShowEngine
    var body: some View {
        Menu {
            Picker("Stimmung den ganzen Abend", systemImage: "sparkles", selection: Binding(get: { show.settings.tvAlways.first }, set: { show.settings.tvAlways = $0.map { [$0] } ?? [] })) {
                Text("Nichts").tag(Atmosphere?.none)
                ForEach(Atmosphere.allCases) { Text($0.title).tag(Atmosphere?.some($0)) }
            }
            .pickerStyle(.menu)
            Picker("Rahmen", systemImage: "photo.artframe", selection: $show.settings.tvFrame) { ForEach(ScreenFrame.allCases) { Text($0.title).tag($0) } }.pickerStyle(.menu)
            Picker("Uhr", systemImage: "clock", selection: $show.settings.tvClock) { ForEach(ScreenCorner.allCases) { Text($0.title).tag($0) } }.pickerStyle(.menu)
            Picker("Schrift", systemImage: "textformat", selection: $show.settings.tvFont) { ForEach(TextFont.allCases) { Text($0.title).tag($0) } }.pickerStyle(.menu)
            Toggle("Fortschrittslinie", systemImage: "minus", isOn: $show.settings.tvProgress)
        } label: { Label("Fernsehbild", systemImage: "tv").font(.subheadline.weight(.medium)) }
    }
}

/// Hält die Show an, solange man Gesichter prüft, und beginnt mit dem Bild, das gerade zu sehen ist.
private struct FaceSheet: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var isOn: Bool
    @State private var wasRunning = false
    func body(content: Content) -> some View {
        content
            .onChange(of: isOn) {
                let show = model.show
                if isOn { wasRunning = !show.isPaused; if wasRunning { show.togglePause() } } else if wasRunning, show.isPaused { show.togglePause() }
            }
            .sheet(isPresented: $isOn) { FaceView(assets: model.show.lately) }
    }
}

private struct ProblemCard: View {
    let text: String
    let close: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            Text(text).multilineTextAlignment(.center)
            Button(action: close) { Text("Schließen").foregroundStyle(.black) }.glassButton(prominent: true)
        }
        .padding(28).pane(in: .rect(cornerRadius: 28)).padding(32)
    }
}

private struct RoundButton: View {
    let symbol: String
    let label: String
    var big = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(big ? .title2 : .body).contentTransition(.symbolEffect(.replace)).frame(width: big ? 44 : 28, height: big ? 44 : 32)
        }
        .glassButton().buttonBorderShape(.circle).accessibilityLabel(label)
    }
}

// MARK: Auf dem Gerät

private struct DevicePlayer: View {
    @Environment(AppModel.self) private var model
    @State private var controls = true
    @State private var hideTask: Task<Void, Never>?
    @State private var showSettings = false
    @State private var toast: String?
    @State private var onScreen: [Person] = []
    @State private var showFaces = false
    private var show: ShowEngine { model.show }

    var body: some View {
        ZStack {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-tvlauf") {
                // Die Fernsehbühne verkleinert, um sie im CI in Bewegung zu prüfen.
                GeometryReader { g in StageView(show: show, role: .tv).frame(width: 1920, height: 1080).scaleEffect(g.size.width / 1920).position(x: g.size.width / 2, y: g.size.height / 2) }
            } else { StageView(show: show) }
            #else
            StageView(show: show)
            #endif
            if let problem = show.problem { ProblemCard(text: problem) { show.stop(); show.dismissProblem() } }
            if controls { overlay.transition(.opacity) }
        }
        .contentShape(.rect)
        .onTapGesture { withAnimation(.smooth(duration: 0.35)) { controls.toggle() }; scheduleHide() }
        .gesture(DragGesture(minimumDistance: 40).onEnded { v in
            if v.translation.height > 120, abs(v.translation.width) < 80 { show.stop() } else if v.translation.width < -60 { show.next() } else if v.translation.width > 60 { show.previous() }
        })
        .simultaneousGesture(MagnifyGesture().onChanged { v in show.lens = .init(scale: min(5, max(1, v.magnification)), anchor: v.startAnchor) }.onEnded { _ in show.lens = .init() })
        .task(id: show.current?.id) { onScreen = await model.people.persons(on: show.current?.items.map(\.asset) ?? []) }
        .statusBarHidden(!controls)
        .persistentSystemOverlays(controls ? .automatic : .hidden)
        .sheet(isPresented: $showSettings) { SettingsView(isSheet: true) }
        .modifier(FaceSheet(isOn: $showFaces))
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true; scheduleHide() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var overlay: some View {
        VStack(spacing: 14) {
            HStack {
                RoundButton(symbol: "xmark", label: "Beenden") { show.stop(); show.dismissProblem() }
                Spacer()
                if let s = show.session {
                    Text(s.title).font(.footnote.weight(.semibold)).lineLimit(1).padding(.horizontal, 16).padding(.vertical, 10).pane()
                }
                Spacer()
                RoundButton(symbol: "slider.horizontal.3", label: "Einstellungen") { showSettings = true }
            }
            Spacer()
            if let toast { Text(toast).font(.callout).padding(.horizontal, 18).padding(.vertical, 10).pane().transition(.opacity) }
            if let track = show.music.title { Label(track, systemImage: "music.note").font(.footnote).padding(.horizontal, 14).padding(.vertical, 8).pane() }
            GlassEffectContainer(spacing: 14) {
                HStack(spacing: 14) {
                    RoundButton(symbol: "backward.fill", label: "Vorherige Folie") { show.previous(); scheduleHide() }
                    RoundButton(symbol: show.isPaused ? "play.fill" : "pause.fill", label: show.isPaused ? "Weiter" : "Pause", big: true) { show.togglePause(); scheduleHide() }
                    RoundButton(symbol: "forward.fill", label: "Nächste Folie") { show.next(); scheduleHide() }
                    RoundButton(symbol: "person.crop.circle.badge.questionmark", label: "Wer ist hier zu sehen?") { showFaces = true }
                    Menu { MoreMenu(show: show, onScreen: onScreen, showFaces: $showFaces, flash: flash) } label: { Image(systemName: "ellipsis").font(.body).frame(width: 28, height: 32) }
                        .glassButton().buttonBorderShape(.circle).accessibilityLabel("Mehr")
                }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
    }

    private func scheduleHide() {
        hideTask?.cancel()
        guard controls else { return }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, !showSettings else { return }
            withAnimation(.smooth(duration: 0.6)) { controls = false }
        }
    }

    private func flash(_ text: String) {
        withAnimation { toast = text }
        Task { try? await Task.sleep(for: .seconds(2)); withAnimation { if toast == text { toast = nil } } }
    }
}

// MARK: Fernbedienung für den Fernseher

/// Kleine Porträts der Menschen, die gerade zu sehen sind.
private struct OnScreenRow: View {
    @Environment(AppModel.self) private var model
    let persons: [Person]
    let flash: (String) -> Void
    var body: some View {
        ForEach(persons) { p in
            Menu {
                Button("Nur Bilder mit \(p.name ?? "dieser Person")", systemImage: "play") { Task { await model.play(.people([p.id], together: false), title: p.name ?? "Ein Lieblingsmensch") } }
                Button("Nie zeigen", systemImage: "eye.slash", role: .destructive) { model.people.setHidden(p, true); flash("\(p.name ?? "Diese Person") wird nicht mehr gezeigt") }
            } label: { PersonBadge(person: p, isOn: false, size: 64).frame(width: 84) }
                .buttonStyle(.plain).task { await model.people.loadPortrait(p) }
        }
    }
}

struct RemoteView: View {
    @Environment(AppModel.self) private var model
    @State private var showSettings = false
    @State private var showSearch = false
    @State private var isDimmed = false
    @State private var brightness: CGFloat?
    @State private var toast: String?
    @State private var base = ShowEngine.Lens()
    @State private var onScreen: [Person] = []
    @State private var showFaces = false
    private var show: ShowEngine { model.show }

    var body: some View {
        ZStack {
            AmbientBackground()
            Color.clear.overlay { if let b = show.current?.backdrop { Image(uiImage: b).resizable().scaledToFill().opacity(0.35) } }
                .clipped().ignoresSafeArea().allowsHitTesting(false)
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: 22) {
                        header
                        screen(width: min(geo.size.width - 32, 760))
                        info
                        if let slide = show.current, case .quiz(let q) = slide.content { quiz(slide, q) } else { reactions }
                        transport
                        if let slide = show.current, slide.items.count > 1 { singles(slide) }
                        if !onScreen.isEmpty { strip("Gerade zu sehen") { OnScreenRow(persons: onScreen, flash: flash) } }
                        if !show.queue.isEmpty { upNext }
                        quick
                    }
                    .padding(.horizontal, 16).padding(.bottom, 30).frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
            if let problem = show.problem { ProblemCard(text: problem) { show.stop(); show.dismissProblem() } }
            if let toast { Text(toast).font(.callout).padding(.horizontal, 18).padding(.vertical, 10).pane().frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 20).transition(.opacity) }
            if isDimmed { Color.black.ignoresSafeArea().onTapGesture { dim(false) }.accessibilityLabel("Bildschirm wieder einschalten") }
        }
        .statusBarHidden(isDimmed).persistentSystemOverlays(isDimmed ? .hidden : .automatic)
        .sheet(isPresented: $showSettings) { SettingsView(isSheet: true) }
        .modifier(FaceSheet(isOn: $showFaces))
        .task(id: show.current?.id) { onScreen = await model.people.persons(on: show.current?.items.map(\.asset) ?? []) }
        .sheet(isPresented: $showSearch) { SearchView(isSheet: true) }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; dim(false) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in dim(false) }
    }

    private var header: some View {
        HStack {
            RoundButton(symbol: "chevron.down", label: "Fernbedienung einklappen") { withAnimation(.smooth) { model.isRemoteHidden = true } }
            Spacer()
            VStack(spacing: 2) {
                Text(show.session?.title ?? "").font(.headline).lineLimit(1)
                Label("Läuft auf dem Fernseher", systemImage: "airplay.video").font(.caption).foregroundStyle(Theme.gold)
            }
            Spacer()
            RoundButton(symbol: "person.crop.circle.badge.questionmark", label: "Wer ist hier zu sehen?") { showFaces = true }
            RoundButton(symbol: "xmark", label: "Show beenden") { show.stop(); show.dismissProblem() }
        }
    }

    /// Vorschau und Lupe zugleich: Was hier vergrößert wird, wächst auch auf dem Fernseher.
    private func screen(width: CGFloat) -> some View {
        let tv = model.tv ?? CGSize(width: 16, height: 9), w = min(width, 420 * tv.width / tv.height), h = w * tv.height / tv.width
        return StageView(show: show, role: .preview)
            .frame(width: w, height: h)
            .clipShape(.rect(cornerRadius: 22, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.2)) }
            .overlay(alignment: .bottom) { countdown.padding(.horizontal, 22).offset(y: 12) }
            .shadow(color: .black.opacity(0.5), radius: 30, y: 14)
            .contentShape(.rect)
            .gesture(MagnifyGesture().onChanged { v in show.lens = .init(scale: min(5, max(1, base.scale * v.magnification)), anchor: base.scale > 1.05 ? base.anchor : v.startAnchor) }.onEnded { _ in settle() })
            .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { v in
                guard base.scale > 1.05 else { return }
                let k = base.scale - 1
                show.lens = .init(scale: base.scale, anchor: UnitPoint(x: min(1, max(0, base.anchor.x - v.translation.width / w / k)), y: min(1, max(0, base.anchor.y - v.translation.height / h / k))))
            }.onEnded { v in
                if base.scale > 1.05 { settle() } else if v.translation.width < -50 { show.next() } else if v.translation.width > 50 { show.previous() }
            })
            .onTapGesture(count: 2) { p in
                show.lens = show.lens.scale > 1.05 ? .init() : .init(scale: 2.5, anchor: UnitPoint(x: p.x / w, y: p.y / h)); settle()
            }
            .onChange(of: show.current?.id) { base = .init() }
            .accessibilityLabel("Vorschau des Fernsehers")
    }

    private func settle() { if show.lens.scale < 1.15 { show.lens = .init() }; base = show.lens }

    private var countdown: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: show.isPaused)) { t in
            let length = show.current?.duration(show.live.duration) ?? 1, done = show.isPaused || show.lens.scale > 1.05 ? 0 : min(1, t.date.timeIntervalSince(show.slideStarted) / length)
            Capsule().fill(.white.opacity(0.25)).overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(Theme.gold).frame(width: g.size.width * done) } }.frame(height: 3)
        }
        .accessibilityHidden(true)
    }

    private var info: some View {
        VStack(spacing: 4) {
            Text(show.current?.label.text ?? "").font(.system(.title2, design: .serif, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.7)
            if show.lens.scale > 1.05 { Text("Vergrößert. Doppeltippen zeigt wieder alles.").font(.subheadline).foregroundStyle(Theme.gold) }
            else if let s = show.current?.info.subtitle, !s.isEmpty { Text(s).font(.subheadline).foregroundStyle(.secondary) }
        }
        .multilineTextAlignment(.center).frame(minHeight: 52)
    }

    private var reactions: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(["❤️", "😍", "😂", "🥹", "👏", "🎉"], id: \.self) { e in
                    Button { show.react(e) } label: { Text(e).font(.title2).frame(width: 46, height: 46) }.buttonStyle(PressStyle()).pane(in: .circle, touch: true)
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: show.reactions.count)
        .accessibilityElement(children: .contain).accessibilityLabel("Reaktion auf den Fernseher schicken")
    }

    private func quiz(_ slide: Slide, _ q: Quiz) -> some View {
        VStack(spacing: 10) {
            ForEach(Array(q.options.enumerated()), id: \.offset) { i, option in
                let right = slide.isRevealed && i == q.answer
                Button { show.answer(i) } label: { Text(option).font(.headline).foregroundStyle(right ? .black : .white).frame(maxWidth: .infinity).frame(height: 50) }
                    .buttonStyle(PressStyle()).pane(in: .rect(cornerRadius: 20), touch: true, tint: right ? Theme.gold : slide.picked == i ? .red.opacity(0.6) : nil)
                    .disabled(slide.isRevealed)
            }
            if show.score.total > 0 { Text("\(show.score.right) von \(show.score.total) richtig").font(.subheadline.weight(.medium)).foregroundStyle(.secondary) }
        }
    }

    private var transport: some View {
        GlassEffectContainer(spacing: 14) {
            HStack(spacing: 14) {
                RoundButton(symbol: "moon.fill", label: "Dieses Display abdunkeln") { dim(true) }
                RoundButton(symbol: "backward.fill", label: "Vorherige Folie") { show.previous() }
                RoundButton(symbol: show.isPaused ? "play.fill" : "pause.fill", label: show.isPaused ? "Weiter" : "Pause", big: true) { show.togglePause() }
                RoundButton(symbol: "forward.fill", label: "Nächste Folie") { show.next() }
                Menu { MoreMenu(show: show, onScreen: onScreen, showFaces: $showFaces, flash: flash) } label: { Image(systemName: "ellipsis").frame(width: 28, height: 32) }.glassButton().buttonBorderShape(.circle).accessibilityLabel("Mehr")
            }
        }
    }

    private func singles(_ slide: Slide) -> some View {
        strip("Ein Bild groß zeigen") {
            ForEach(slide.items) { item in
                Button { show.spotlight(item) } label: { PhotoCell(item: item, size: CGSize(width: 84, height: 84), radius: 18, zoom: 1) }.buttonStyle(PressStyle()).accessibilityLabel("Dieses Bild groß zeigen")
            }
        }
    }

    private var upNext: some View {
        strip("Als Nächstes") {
            ForEach(show.queue) { s in
                Button { show.jump(to: s) } label: {
                    ZStack(alignment: .bottomLeading) {
                        if let item = s.items.first { PhotoCell(item: item, size: CGSize(width: 148, height: 84), radius: 0, zoom: 1) }
                        else if let map = s.miniMap ?? s.poster { Image(uiImage: map).resizable().scaledToFill().frame(width: 148, height: 84) }
                        LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                        Label(s.label.text, systemImage: s.label.symbol).font(.caption2.weight(.semibold)).lineLimit(1).padding(8)
                    }
                    .frame(width: 148, height: 84).background(.white.opacity(0.08)).clipShape(.rect(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(PressStyle())
            }
        }
    }

    private func strip<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            ScrollView(.horizontal) { HStack(spacing: 10) { content() } }.scrollIndicators(.hidden).scrollClipDisabled()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var quick: some View {
        @Bindable var show = model.show
        return VStack(spacing: 16) {
            HStack(spacing: 10) {
                Button { showSearch = true } label: { Label("Suchen", systemImage: "magnifyingglass").frame(maxWidth: .infinity).frame(height: 30) }
                Button { model.surprise() } label: { Label("Überraschen", systemImage: "dice.fill").frame(maxWidth: .infinity).frame(height: 30) }
                Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3").frame(width: 30, height: 30) }.accessibilityLabel("Einstellungen")
            }
            .glassButton()
            VStack(spacing: 14) {
                HStack { ProgramMenu(show: show); Spacer(); ScreenMenu(show: show) }
                Label { Slider(value: $show.settings.duration, in: 5...60, step: 1) { Text("Tempo") } } icon: { Image(systemName: "timer").accessibilityHidden(true) }.disabled(show.program != nil)
                if show.settings.music != .off, show.settings.music != .external {
                    Label { Slider(value: $show.settings.volume, in: 0.05...1) { Text("Lautstärke") } } icon: { Image(systemName: "speaker.wave.2.fill").accessibilityHidden(true) }
                }
                if show.settings.keepPlaying { Label(model.away.isReady ? "Läuft weiter, wenn du die App verlässt" : model.away.isPreparing ? "Weiterlaufen ohne App wird vorbereitet" : "Weiterlaufen ohne App folgt gleich", systemImage: model.away.isReady ? "checkmark.circle.fill" : "hourglass").font(.footnote).foregroundStyle(model.away.isReady ? Theme.gold : .secondary).frame(maxWidth: .infinity, alignment: .leading) }
                if let track = show.music.title { Label(track, systemImage: "music.note").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
            }
            .padding(18).pane(in: .rect(cornerRadius: 26))
        }
    }

    /// Der Fernseher läuft weiter, das iPhone wird schwarz und spart Akku.
    private func dim(_ on: Bool) {
        let screen = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.session.role == .windowApplication }?.screen
        if on { brightness = screen?.brightness; screen?.brightness = 0 } else if let b = brightness { screen?.brightness = b; brightness = nil }
        withAnimation { isDimmed = on }
    }

    private func flash(_ text: String) {
        withAnimation { toast = text }
        Task { try? await Task.sleep(for: .seconds(2)); withAnimation { if toast == text { toast = nil } } }
    }
}
