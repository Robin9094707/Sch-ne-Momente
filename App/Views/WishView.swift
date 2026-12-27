import Photos
import SwiftUI

/// Aus einer Beschreibung wird eine Sammlung, die sich von selbst mit neuen Bildern füllt.
struct WishView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var wish: Wish?
    @State private var result: SearchService.Result?
    @State private var task: Task<Void, Never>?
    @State private var opened: Opened?
    @FocusState private var isTyping: Bool
    private struct Opened: Identifiable { let id: String }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    field
                    if let stage = model.search.stage { working(stage) } else if let result { found(result) } else { ideas }
                }
                .padding(.vertical, 12).padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { AmbientBackground() }
            .navigationTitle("Momente aus Worten").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fertig", systemImage: "xmark") { dismiss() } }
        }
        .preferredColorScheme(.dark)
        .fullScreenCover(item: $opened) { PhotoViewer(assets: result?.assets.reversed() ?? [], id: $0.id) }
        .onDisappear { task?.cancel() }
        .onAppear {
            #if DEBUG
            if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-wunsch") { text = ProcessInfo.processInfo.arguments[i + 1]; search(); return }
            #endif
            isTyping = true
        }
    }

    private var field: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("Schöne Momente mit mir und meinem Roller", text: $text, axis: .vertical)
                .font(.system(.title2, design: .serif, weight: .medium)).lineLimit(2...5).focused($isTyping).submitLabel(.search)
                .onChange(of: text) { if text.contains("\n") { text = text.replacingOccurrences(of: "\n", with: ""); search() } }
            HStack {
                Text("Alles bleibt auf deinem iPhone").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(action: search) { Label("Finden", systemImage: "sparkles").font(.headline).foregroundStyle(.black).padding(.horizontal, 6).frame(height: 30) }
                    .glassButton(prominent: true).disabled(text.trimmingCharacters(in: .whitespaces).count < 2 || model.search.stage != nil)
            }
        }
        .padding(20)
        .background {
            // Der Schein dreht sich nach der Uhr. Eine Endlos-Animation würde auch Größe und Lage des Feldes erfassen,
            // sobald es sich beim Öffnen, Tippen oder mit der Tastatur bewegt.
            // Bewegt wird er nur, während wirklich gesucht wird.
            TimelineView(.animation(minimumInterval: 1 / 30, paused: model.search.stage == nil && Look.shared.motion != .full)) { t in
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(AngularGradient(colors: [Theme.gold, .pink, .purple, .blue, .teal, Theme.gold], center: .center, angle: .degrees(t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 12) * 30)))
                    .blur(radius: 22)
            }
            .opacity(model.search.stage == nil ? 0.35 : 0.75).allowsHitTesting(false)
        }
        .pane(in: .rect(cornerRadius: 30)).padding(.horizontal, 20)
        .animation(.smooth, value: model.search.stage)
    }

    private func working(_ stage: SearchService.Stage) -> some View {
        VStack(spacing: 16) {
            Image(systemName: stage == .reading ? "text.magnifyingglass" : stage == .looking ? "photo.stack" : "eye.fill").font(.system(size: 44)).foregroundStyle(Theme.gold)
                .contentTransition(.symbolEffect(.replace)).symbolEffect(.breathe)
            Text(stage.rawValue + " …").font(.headline)
            if let p = model.search.stageFraction { ProgressView(value: p).tint(Theme.gold).frame(maxWidth: 220) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 50)
    }

    private var ideas: some View {
        let names = model.people.visiblePersons.compactMap(\.name).prefix(2)
        let list = names.map { "\($0) lacht in die Kamera" } + ["Ich und meine Mama im Sommer", "Meine Familie an Weihnachten, ganz ruhig", "Ich auf dem Fahrrad", "Abendessen im Freien mit Freunden", "Sonnenuntergang am Wasser", "Spaziergang im verschneiten Wald", "Ein Hund auf der Wiese", "Unterwegs mit dem Auto im Sommer"]
        return VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Beschreib es einfach", "Wer, was, wo und wann. Wie du es auch jemandem erzählen würdest.")
            Flow(spacing: 10) { ForEach(list, id: \.self) { s in Button { text = s; search() } label: { Text(s).font(.subheadline.weight(.medium)).padding(.horizontal, 16).padding(.vertical, 10) }.buttonStyle(PressStyle()).pane(touch: true) } }.padding(.horizontal, 20)
            if model.index.isWorking { Label("Erst \(Int(model.index.fraction * 100)) % deiner Bilder sind neu entdeckt. Die Sammlung wächst von selbst weiter.", systemImage: "hourglass").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 20) }
        }
    }

    @ViewBuilder private func found(_ r: SearchService.Result) -> some View {
        if r.filter.needsMe { whoAreYou }
        if !r.filter.terms.isEmpty || !r.filter.slots.isEmpty || r.filter.program != nil { SlotSentence(filter: r.filter) }
        if let slot = r.filter.slots.first {
            SlotQuestion(slot: slot, answered: search).id(slot.key).transition(.opacity)
        } else if r.filter.isEmpty {
            if !r.filter.needsMe { vague(r) }
        } else { hits(r) }
    }

    private func questions(_ r: SearchService.Result) -> [FollowUp] {
        let d = model.discover
        return FollowUp.next(for: r.filter, count: r.assets.count, in: .init(people: model.people.visiblePersons.compactMap(\.name), years: d.allYears, places: d.places.map { $0.title.components(separatedBy: ",")[0] }.filter { !$0.isEmpty }, topics: d.topics.compactMap { if case .topic(let t) = $0.source { t } else { nil } }))
    }

    private func pick(_ a: FollowUp.Answer) { text = FollowUp.add(a, to: text); search() }

    /// Zu ungenau, um etwas auszusuchen: lieber nachfragen als raten.
    private func vague(_ r: SearchService.Result) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            SectionTitle("Erzähl mir noch ein bisschen", "Damit ich genau die richtigen Bilder finde. Ein Tipp genügt.")
            FollowUps(questions: questions(r), pick: pick)
            Button { let p = r.filter.program, m = r.filter.minutes; dismiss(); Task { await model.play(.all, title: "Alle Momente", program: p); if let m { model.show.setTimer(minutes: m) } } } label: { Label("Egal, zeig mir alles", systemImage: "dice.fill").font(.headline).frame(height: 32).padding(.horizontal, 6) }.glassButton().padding(.horizontal, 20)
        }
    }

    @ViewBuilder private func hits(_ r: SearchService.Result) -> some View {
        if r.assets.isEmpty {
            ContentUnavailableView("Dazu habe ich nichts gefunden", systemImage: "photo.on.rectangle.angled", description: Text(model.index.isWorking ? "Deine Bilder werden gerade noch entdeckt. Merk dir die Beschreibung, dann füllt sie sich von selbst." : "Versuche es mit anderen Worten oder lass etwas weg."))
            if model.index.isWorking, let w = wish { Button("Beschreibung merken") { model.search.keep(w); dismiss() }.glassButton().frame(maxWidth: .infinity) }
        } else if r.isUnsure {
            VStack(alignment: .leading, spacing: 6) {
                Text("Meinst du vielleicht das?").font(.system(.title3, design: .serif, weight: .semibold))
                Text("Sicher bin ich mir hier nicht. Halte ein passendes Bild gedrückt und wähle „Genau das meine ich“, dann suche ich danach weiter.").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
            PhotoGrid(assets: Array(r.assets.reversed()), judge: judge) { opened = Opened(id: $0.localIdentifier) }
        } else {
            HStack(spacing: 12) {
                Button { play() } label: { Label("Abspielen", systemImage: model.tv == nil ? "play.fill" : "play.tv.fill").font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 36) }.glassButton(prominent: true).disabled(model.isPreparing)
                let kept = wish.map { w in model.search.wishes.contains { $0.id == w.id } } ?? false
                Button { if let w = wish { withAnimation(.bouncy) { kept ? model.search.remove(w) : model.search.keep(w) } } } label: { Label(kept ? "Gemerkt" : "Merken", systemImage: kept ? "bookmark.fill" : "bookmark").contentTransition(.symbolEffect(.replace)).frame(height: 36).padding(.horizontal, 6) }.glassButton()
            }
            .padding(.horizontal, 20)
            let more = questions(r)
            if !more.isEmpty { SectionTitle("Darf es genauer sein?", "\(r.assets.count.formatted()) Bilder passen. Damit wird die Show persönlicher."); FollowUps(questions: more, pick: pick) }
            Text("\(r.assets.count.formatted()) \(r.assets.count == 1 ? "Bild" : "Bilder"). Halte ein Bild gedrückt, um zu sagen, ob es passt. So lernt die Sammlung zum Beispiel, wie dein eigener Roller aussieht.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 20)
            PhotoGrid(assets: Array(r.assets.reversed()), judge: judge) { opened = Opened(id: $0.localIdentifier) }
        }
    }

    private var whoAreYou: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Wer davon bist du?", "Dann verstehe ich „mich“ und „mir“.")
            ScrollView(.horizontal) {
                HStack(spacing: 14) { ForEach(model.people.visiblePersons.prefix(30)) { p in Button { model.people.me = p.id; search() } label: { PersonBadge(person: p, isOn: false, size: 72) }.buttonStyle(PressStyle()).task { await model.people.loadPortrait(p) } } }.padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func search() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count > 1 else { return }
        isTyping = false
        if wish?.text != t { wish = Wish(text: t, title: t.prefix(1).uppercased() + t.dropFirst()) }
        task?.cancel()
        task = Task { let r = await model.find(t, wish: wish, checks: true); if !Task.isCancelled { withAnimation(.smooth) { result = r } } }
    }

    private func judge(_ a: PHAsset, _ fits: Bool) {
        guard var w = wish else { return }
        w.judge(a.localIdentifier, fits)
        wish = w
        if model.search.wish(w.id) != nil { model.search.keep(w) }
        search()
    }

    private func play() {
        guard let w = wish else { return }
        model.search.keep(w); dismiss()
        Task { await model.play(.wish(w.id), title: w.title) }
    }
}

/// Zeigt, wer auf den zuletzt gezeigten Bildern erkannt wurde. Ein Tipp blendet Menschen aus oder wieder ein.
struct FaceView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let assets: [PHAsset]
    @State private var id: String?
    @State private var image: UIImage?
    @State private var faces: [PeopleStore.Face] = []
    @State private var others: [Person] = []
    @State private var tapped: PeopleStore.Face?
    @State private var isLoading = true

    init(assets: [PHAsset]) { self.assets = assets; _id = State(initialValue: assets.first?.localIdentifier) }
    private var asset: PHAsset? { assets.first { $0.localIdentifier == id } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                picture
                Text(hint).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 24)
                if !isLoading, let asset { byHand(asset) }
                if !others.isEmpty { chips }
                ScrollViewReader { reader in
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 8) {
                            ForEach(assets, id: \.localIdentifier) { a in
                                Button { withAnimation(.smooth) { id = a.localIdentifier } } label: {
                                    AssetImage(asset: a, pixel: 240).frame(width: 66, height: 66).clipShape(.rect(cornerRadius: 14, style: .continuous))
                                        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.gold, lineWidth: a.localIdentifier == id ? 3 : 0) }
                                        .overlay { if !model.allows(a) { Image(systemName: "eye.slash.fill").foregroundStyle(.white).shadow(radius: 4) } }
                                }
                                .buttonStyle(PressStyle()).accessibilityLabel("Zuletzt gezeigtes Bild")
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .scrollIndicators(.hidden).frame(height: 70)
                    .onChange(of: id) { if let id { withAnimation { reader.scrollTo(id, anchor: .center) } } }
                }
            }
            .padding(.vertical, 12).background { AmbientBackground() }
            .navigationTitle("Wer ist hier zu sehen?").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { NavigationLink { HiddenPeopleView() } label: { Label("Alle ausgeblendeten", systemImage: "eye.slash") } }
                ToolbarItem(placement: .topBarTrailing) { Button("Fertig", systemImage: "checkmark") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
        .task(id: id) { await load() }
        .confirmationDialog(tapped?.person?.name ?? "Dieses Gesicht", isPresented: Binding(get: { tapped != nil }, set: { if !$0 { tapped = nil } }), titleVisibility: .visible, presenting: tapped) { f in actions(f) }
        .sensoryFeedback(.success, trigger: model.people.hidden)
    }

    private var hint: String {
        if isLoading { return "Gesichter werden gesucht …" }
        if faces.isEmpty { return "Auf diesem Bild ist kein Gesicht zu erkennen. Ist hier trotzdem jemand zu sehen, sag mir, wer es ist, oder sperre das Bild." }
        return "Tippe auf ein Gesicht, um diesen Menschen überall und dauerhaft auszublenden oder wieder einzublenden."
    }

    private var picture: some View {
        GeometryReader { g in
            if let image {
                let k = min(g.size.width / image.size.width, g.size.height / image.size.height), w = image.size.width * k, h = image.size.height * k
                Image(uiImage: image).resizable().frame(width: w, height: h).clipShape(.rect(cornerRadius: 22, style: .continuous))
                    .overlay(alignment: .topLeading) {
                        ForEach(faces) { f in
                            let d = max(48, max(f.box.width * w, f.box.height * h) * 1.35), isOut = f.person.map(model.people.isHidden) ?? false
                            Button { tapped = f } label: {
                                Circle().fill(isOut ? Color.black.opacity(0.55) : Color.clear).overlay { Circle().strokeBorder(isOut ? Color.white : f.person == nil ? Color.white.opacity(0.7) : Theme.gold, style: StrokeStyle(lineWidth: 3, dash: f.person == nil ? [7, 5] : [])) }
                                    .overlay { if isOut { Image(systemName: "eye.slash.fill").font(.title2).foregroundStyle(.white) } }
                                    .overlay(alignment: .bottom) { Text(f.person?.name ?? (f.person == nil ? "Wer?" : "Ohne Namen")).font(.caption.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 4).background(.black.opacity(0.6), in: .capsule).fixedSize().offset(y: 14) }
                                    .frame(width: d, height: d).contentShape(.circle)
                            }
                            .buttonStyle(PressStyle()).position(x: f.box.midX * w, y: f.box.midY * h).transition(.scale.combined(with: .opacity))
                        }
                    }
                    .frame(width: g.size.width, height: g.size.height)
            } else { ProgressView().frame(width: g.size.width, height: g.size.height) }
        }
        .padding(.horizontal, 16)
    }

    /// Hilft, wenn die Erkennung jemanden ganz übersehen hat.
    private func byHand(_ asset: PHAsset) -> some View {
        let people = model.people, isBlocked = model.show.sessions.blocked.contains(asset.localIdentifier)
        let known = people.persons.filter { p in (p.name != nil || people.isHidden(p)) && !others.contains { $0.id == p.id } && !faces.contains { $0.person?.id == p.id } }
        return HStack(spacing: 10) {
            if !known.isEmpty {
                Menu {
                    ForEach(known.prefix(30)) { p in
                        Button(p.name ?? "Ausgeblendete Person", systemImage: people.isHidden(p) ? "eye.slash" : "person") { people.tag(asset.localIdentifier, as: p); Task { await load() } }
                    }
                } label: { Label("Hier ist noch …", systemImage: "person.badge.plus").font(.subheadline.weight(.medium)).frame(height: 28) }
            }
            Button {
                if isBlocked { model.show.sessions.unblock([asset.localIdentifier]) } else { model.show.sessions.block([asset.localIdentifier]); model.show.purge() }
            } label: { Label(isBlocked ? "Bild wieder zeigen" : "Bild nie zeigen", systemImage: isBlocked ? "eye" : "eye.slash").font(.subheadline.weight(.medium)).frame(height: 28) }
        }
        .glassButton()
    }

    private var chips: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Ebenfalls erkannt").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 20)
            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    ForEach(others) { p in Button { withAnimation { model.people.setHidden(p, !model.people.isHidden(p)) } } label: { PersonBadge(person: p, isOn: false, isHidden: model.people.isHidden(p), size: 60) }.buttonStyle(PressStyle()).task { await model.people.loadPortrait(p) } }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }

    @ViewBuilder private func actions(_ f: PeopleStore.Face) -> some View {
        let people = model.people
        if let p = f.person {
            if people.isHidden(p) { Button("Wieder einblenden") { withAnimation { people.setHidden(p, false) } } }
            else { Button("\(p.name ?? "Diesen Menschen") nie mehr zeigen", role: .destructive) { withAnimation { people.setHidden(p, true) } } }
        } else {
            // Übersehene Gesichter lassen sich jemandem zuordnen.
            ForEach(people.persons.filter { $0.name != nil || people.isHidden($0) }.prefix(12)) { p in
                Button("Das ist \(p.name ?? "eine ausgeblendete Person")") { if let asset { people.tag(asset.localIdentifier, as: p); Task { await load() } } }
            }
        }
        if let asset {
            if model.show.sessions.blocked.contains(asset.localIdentifier) { Button("Dieses Bild wieder zeigen") { model.show.sessions.unblock([asset.localIdentifier]) } }
            else { Button("Nur dieses Bild nie mehr zeigen", role: .destructive) { model.show.sessions.block([asset.localIdentifier]); model.show.purge() } }
        }
        Button("Abbrechen", role: .cancel) {}
    }

    private func load() async {
        guard let asset else { return }
        isLoading = true; image = nil; faces = []; others = []
        guard let r = await ImageLoader.shared.load(asset, maxPixel: 1600), !Task.isCancelled else { isLoading = false; return }
        withAnimation(.smooth) { image = r.image }
        let boxes = await PhotoAnalyzer.faces(r.image), found = await model.people.faces(in: asset, boxes: boxes)
        let named = Set(found.compactMap { $0.person?.id }), all = await model.people.persons(on: [asset])
        guard !Task.isCancelled else { return }
        withAnimation(.bouncy) { faces = found; others = all.filter { !named.contains($0.id) }; isLoading = false }
    }
}

/// Weiterlaufen, auch wenn man die App verlässt.
struct AwayView: View {
    @Environment(AppModel.self) private var model
    let title: String
    let assets: [PHAsset]
    @State private var minutes = 10

    var body: some View {
        let away = model.away
        VStack(alignment: .leading, spacing: 16) {
            switch away.state {
            case .idle, .failed:
                if case .failed(let m) = away.state { Text(m).font(.footnote).foregroundStyle(.orange) }
                Picker("Länge", selection: $minutes) { ForEach([5, 10, 20], id: \.self) { Text("\($0) Min.").tag($0) } }.pickerStyle(.segmented)
                Button { away.prepare(assets, title: title, insights: model.index.insights, minutes: minutes, volume: model.show.settings.music == .off ? 0 : model.show.settings.volume, gentle: model.show.isActive) } label: { Label("Vorbereiten", systemImage: "wand.and.sparkles").font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 34) }
                    .glassButton(prominent: true).disabled(assets.isEmpty)
            case .preparing(let p):
                ProgressView(value: p) { Text("Show wird vorbereitet …") } currentValueLabel: { Text("\(Int(p * 100)) %").monospacedDigit() }.tint(Theme.gold)
                Text("Lass die App so lange geöffnet.").font(.footnote).foregroundStyle(.secondary)
                Button("Abbrechen") { away.discard() }.glassButton()
            case .ready, .playing:
                HStack(spacing: 14) {
                    if away.state == .ready { Button { if model.show.isActive, !model.show.isPaused { model.show.togglePause() }; away.play() } label: { Label("Starten", systemImage: "play.fill").font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 34) }.glassButton(prominent: true) }
                    else {
                        Button { away.toggle() } label: { Label(away.isPaused ? "Weiter" : "Pause", systemImage: away.isPaused ? "play.fill" : "pause.fill").frame(maxWidth: .infinity).frame(height: 34) }.glassButton()
                        Button { away.stop() } label: { Image(systemName: "stop.fill").frame(width: 28, height: 34) }.glassButton().accessibilityLabel("Beenden")
                    }
                    RouteButton().frame(width: 44, height: 44).accessibilityLabel("Fernseher wählen")
                }
                if away.state == .playing { FilmSurface(player: away.player).aspectRatio(16 / 9, contentMode: .fit).clipShape(.rect(cornerRadius: 18, style: .continuous)) }
                Label(away.isOnTV ? "Läuft auf dem Fernseher. Du kannst die App jetzt verlassen." : "Tippe auf das AirPlay-Symbol und wähle deinen Fernseher.", systemImage: away.isOnTV ? "checkmark.circle.fill" : "airplay.video").font(.footnote).foregroundStyle(away.isOnTV ? Theme.gold : .secondary)
            }
        }
        .padding(18).pane(in: .rect(cornerRadius: 24)).animation(.smooth, value: away.state)
    }
}
