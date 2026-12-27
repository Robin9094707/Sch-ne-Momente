import AVFoundation
import Charts
import MapKit
import Photos
import SwiftUI

/// Ziel einer Karte: eine Sammlung mit Titelbild, Raster und Abspielknopf.
struct Showcase: Hashable { let source: ShowSource; let title: String; var origin = "" }

extension View {
    func showcases(_ space: Namespace.ID) -> some View {
        navigationDestination(for: Showcase.self) { ShowcaseView(showcase: $0).navigationTransition(.zoom(sourceID: $0, in: space)) }
    }
}

struct ShowcaseView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let showcase: Showcase
    @State private var assets: [PHAsset]?
    @State private var opened: Opened?
    @State private var showFilm = false
    @State private var showAway = false
    private struct Opened: Identifiable { let id: String }

    private var best: PHAsset? {
        (assets ?? []).filter { $0.mediaType == .image }.max { score($0) < score($1) } ?? assets?.first
    }
    private var wish: Wish? { if case .wish(let id) = showcase.source { model.search.wish(id) } else { nil } }
    private func score(_ a: PHAsset) -> Float { (model.index.insights[a.localIdentifier]?.score ?? 0) + (a.isFavorite ? 0.7 : 0) }

    var body: some View {
        let session = model.show.sessions.session(for: showcase.source)
        ScrollView {
            VStack(spacing: 22) {
                header
                HStack(spacing: 12) {
                    Button { Task { await model.play(showcase.source, title: showcase.title) } } label: {
                        HStack { if model.isPreparing { ProgressView().tint(.black) } else { Image(systemName: model.tv == nil ? "play.fill" : "play.tv.fill") }; Text(session?.seen.isEmpty == false ? "Weiterschauen" : "Abspielen") }
                            .font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 36)
                    }
                    .glassButton(prominent: true)
                    if session?.seen.isEmpty == false {
                        Button { Task { await model.play(showcase.source, title: showcase.title, fresh: true) } } label: { Image(systemName: "arrow.counterclockwise").frame(width: 28, height: 36) }.glassButton().accessibilityLabel("Von vorne beginnen")
                    }
                    if (assets?.count ?? 0) > 60 {
                        Button {
                            let best = FilmMaker.pick(assets ?? [], insights: model.index.insights, count: 40)
                            Task { await model.play(.picked(best.map(\.localIdentifier)), title: "Das Beste: \(showcase.title)", fresh: true) }
                        } label: { Image(systemName: "star.fill").frame(width: 28, height: 36) }.glassButton().accessibilityLabel("Nur die 40 besten Bilder abspielen")
                    }
                    Button { showAway = true } label: { Image(systemName: "airplay.video").frame(width: 28, height: 36) }.glassButton().accessibilityLabel("Ohne App auf dem Fernseher weiterlaufen lassen")
                    Button { showFilm = true } label: { Image(systemName: "film.stack").frame(width: 28, height: 36) }.glassButton().accessibilityLabel("Film erstellen")
                }
                .disabled(assets?.isEmpty != false || model.isPreparing).padding(.horizontal, 20)
                if let session, !session.seen.isEmpty { ProgressView(value: session.fraction) { Text("\(session.seen.count.formatted()) von \(session.total.formatted()) gesehen").font(.caption).foregroundStyle(.secondary) }.padding(.horizontal, 24) }
                if let assets {
                    if assets.isEmpty { ContentUnavailableView("Hier ist noch nichts", systemImage: "photo.on.rectangle.angled", description: Text("Sobald deine Fotos entdeckt sind, füllt sich diese Sammlung.")) } else { PhotoGrid(assets: assets, judge: wish == nil ? nil : { a, fits in if var w = wish { w.judge(a.localIdentifier, fits); model.search.keep(w) } }) { opened = Opened(id: $0.localIdentifier) } }
                } else { ProgressView().padding(40) }
            }
            .padding(.bottom, 40)
        }
        .ignoresSafeArea(edges: .top)
        .background { AmbientBackground() }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if let w = wish { Menu("Mehr", systemImage: "ellipsis") { Button("Sammlung löschen", systemImage: "trash", role: .destructive) { model.search.remove(w); dismiss() } } } }
        .task(id: "\(model.veilRevision)\(wish?.liked.count ?? 0)-\(wish?.disliked ?? [])") { assets = await model.assets(of: showcase.source).assets }
        .fullScreenCover(item: $opened) { PhotoViewer(assets: assets ?? [], id: $0.id) }
        
        .sheet(isPresented: $showAway) { ScrollView { VStack(alignment: .leading, spacing: 18) { Label("Ohne App weiterlaufen", systemImage: "airplay.video").font(.title2.weight(.semibold)); Text("iOS hält Apps an, sobald du sie verlässt. Deshalb entsteht hier eine fertige Show mit Musik, die per AirPlay weiterspielt, auch wenn du andere Apps nutzt.").foregroundStyle(.secondary); AwayView(title: showcase.title, assets: assets ?? []) }.padding(28) }.preferredColorScheme(.dark).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $showFilm) { FilmView(title: showcase.title, assets: assets ?? []).presentationDetents([.medium, .large]) }
    }

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
            AssetImage(asset: best, pixel: 1600).mask { Theme.fade }
                .visualEffect { v, g in v.scaleEffect(1 + max(0, g.frame(in: .scrollView).minY) / max(1, g.size.height), anchor: .bottom) }
            LinearGradient(stops: [.init(color: .black.opacity(0.35), location: 0), .init(color: .clear, location: 0.35), .init(color: .black.opacity(0.85), location: 1)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false).mask { Theme.fade }
            VStack(alignment: .leading, spacing: 6) {
                Text(showcase.title).font(.system(size: 40, weight: .semibold, design: .serif)).minimumScaleFactor(0.6).lineLimit(2)
                if let assets, !assets.isEmpty { Text(detail(assets)).font(.subheadline.weight(.medium)).opacity(0.85) }
            }
            .foregroundStyle(.white).shadow(color: .black.opacity(0.4), radius: 8).padding(22)
        }
        .containerRelativeFrame(.vertical) { h, _ in min(520, h * 0.52) }
    }

    private func detail(_ assets: [PHAsset]) -> String {
        let videos = assets.count { $0.mediaType == .video }, photos = assets.count - videos
        let what = [photos > 0 ? "\(photos.formatted()) \(photos == 1 ? "Foto" : "Fotos")" : nil, videos > 0 ? "\(videos.formatted()) \(videos == 1 ? "Video" : "Videos")" : nil].compactMap { $0 }.joined(separator: ", ")
        return [what, ShowEngine.describe(assets.compactMap(\.creationDate).sorted())].filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }
}

struct PhotoGrid: View {
    let assets: [PHAsset]
    /// Nur bei beschriebenen Sammlungen: passt das Bild oder nicht?
    var judge: ((PHAsset, Bool) -> Void)?
    let open: (PHAsset) -> Void
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 4)], spacing: 4) {
            ForEach(assets, id: \.localIdentifier) { a in
                Button { open(a) } label: {
                    AssetImage(asset: a, pixel: 360).aspectRatio(1, contentMode: .fit).clipShape(.rect(cornerRadius: 10, style: .continuous))
                        .overlay(alignment: .bottomTrailing) {
                            if a.mediaType == .video { Label(Duration.seconds(a.duration).formatted(.time(pattern: .minuteSecond)), systemImage: "video.fill").labelStyle(.titleOnly).font(.caption2.weight(.semibold)).foregroundStyle(.white).shadow(radius: 3).padding(6) }
                            else if a.mediaSubtypes.contains(.photoLive) { Image(systemName: "livephoto").font(.caption2).foregroundStyle(.white).shadow(radius: 3).padding(6) }
                            else if a.isFavorite { Image(systemName: "heart.fill").font(.caption2).foregroundStyle(.white).shadow(radius: 3).padding(6) }
                        }
                }
                .contextMenu { if let judge { Button("Genau das meine ich", systemImage: "hand.thumbsup") { judge(a, true) }; Button("Passt nicht", systemImage: "hand.thumbsdown", role: .destructive) { judge(a, false) } } }
                .buttonStyle(PressStyle()).accessibilityLabel(a.creationDate.map { "Bild vom " + $0.formatted(date: .long, time: .omitted) } ?? "Bild")
            }
        }
        .padding(.horizontal, 8)
    }
}

/// Einzelbilder groß ansehen, wischen und heranzoomen.
struct PhotoViewer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var assets: [PHAsset]
    @State private var id: String?
    @State private var zoom: CGFloat = 1
    @State private var showFaces = false
    @State private var seek: Double?
    @State private var hint: String?
    init(assets: [PHAsset], id: String) { _assets = State(initialValue: assets); _id = State(initialValue: id) }
    private var asset: PHAsset? { assets.first { $0.localIdentifier == id } }

    var body: some View {
        let viewer = model.viewer
        ZStack {
            Color.black.ignoresSafeArea()
            if let b = viewer.backdrop { Color.clear.overlay { Image(uiImage: b).resizable().scaledToFill().opacity(0.55) }.clipped().ignoresSafeArea().transition(.opacity) }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) { ForEach(assets, id: \.localIdentifier) { a in FullImage(asset: a, player: viewer.asset?.localIdentifier == a.localIdentifier ? viewer.player : nil).containerRelativeFrame([.horizontal, .vertical]).id(a.localIdentifier) } }.scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging).scrollPosition(id: $id).scrollIndicators(.hidden).ignoresSafeArea()
            .scaleEffect(zoom).gesture(MagnifyGesture().onChanged { zoom = max(1, min(5, $0.magnification)) }.onEnded { _ in withAnimation(.smooth) { zoom = 1 } })
            VStack(spacing: 12) {
                HStack {
                    if model.tv != nil { Label("Auf dem Fernseher", systemImage: "tv.fill").font(.footnote.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 9).pane() }
                    Spacer()
                    round("xmark", "Schließen") { dismiss() }
                }
                Spacer()
                if let hint { Text(hint).font(.footnote).padding(.horizontal, 16).padding(.vertical, 9).pane().transition(.opacity) }
                if viewer.player != nil, viewer.length > 4 { scrubber }
                GlassEffectContainer(spacing: 12) {
                    HStack(spacing: 12) {
                        if viewer.player != nil {
                            round(viewer.isPlaying ? "pause.fill" : "play.fill", viewer.isPlaying ? "Pause" : "Abspielen") { viewer.toggle() }
                            round(viewer.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", viewer.isMuted ? "Ton an" : "Ton aus") { viewer.isMuted.toggle() }
                        }
                        round("person.crop.circle.badge.questionmark", "Wer ist hier zu sehen?") { showFaces = true }
                        if MeaningModel.isAvailable { round("sparkle.magnifyingglass", "Ähnliche Bilder") { similar() } }
                    }
                }
                if let a = asset {
                    VStack(spacing: 2) {
                        if let l = a.location, let name = Places.shared.known(l.coordinate) { Text(name).font(.headline) }
                        if let d = a.creationDate { Text(d.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute().locale(Locale(identifier: "de_DE")))).font(.footnote).foregroundStyle(.secondary) }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 12).pane()
                }
            }
            .padding(16)
        }
        .preferredColorScheme(.dark)
        .task(id: id) { if let asset { viewer.open(asset) } }
        .onDisappear { viewer.close() }
        .sheet(isPresented: $showFaces) { if let asset { FaceView(assets: [asset]) } }
    }

    private var scrubber: some View {
        TimelineView(.animation(minimumInterval: 0.2)) { _ in
            Slider(value: Binding(get: { seek ?? min(model.viewer.time, model.viewer.length) }, set: { seek = $0; model.viewer.time = $0 }), in: 0...max(0.1, model.viewer.length)) { Text("Stelle im Video") } onEditingChanged: { if !$0 { seek = nil } }
                .padding(.horizontal, 18).padding(.vertical, 8).pane()
        }
    }

    private func round(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).contentTransition(.symbolEffect(.replace)).frame(width: 28, height: 32) }.glassButton().buttonBorderShape(.circle).accessibilityLabel(label)
    }

    /// Blättert ab hier durch Bilder, die diesem ähneln.
    private func similar() {
        guard let asset else { return }
        Task {
            let ids = await SearchService.similar(to: asset.localIdentifier).filter { $0 != asset.localIdentifier }
            let rank = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
            let list = await PhotoLibrary.assets(ids: ids).filter(model.allows).sorted { rank[$0.localIdentifier, default: 0] < rank[$1.localIdentifier, default: 0] }
            withAnimation { hint = list.isEmpty ? "Noch keine ähnlichen Bilder gefunden" : "\(list.count) ähnliche Bilder, wische nach links" }
            if !list.isEmpty { assets = [asset] + list; id = asset.localIdentifier }
            try? await Task.sleep(for: .seconds(3)); withAnimation { hint = nil }
        }
    }
}

private struct FullImage: View {
    let asset: PHAsset
    var player: AVPlayer?
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            if let image { Image(uiImage: image).resizable().scaledToFit().transition(.opacity) }
            if let player { FilmSurface(player: player).transition(.opacity) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { if let r = await ImageLoader.shared.load(asset, maxPixel: 2200) { withAnimation { image = r.image } } }
    }
}

// MARK: Suche

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var isSheet = false
    @State private var text = ""
    @State private var result: SearchService.Result?
    @State private var isSearching = false
    @State private var opened: Opened?
    @Namespace private var space
    private struct Opened: Identifiable { let id: String }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if trimmed.isEmpty { ideas } else if let result { found(result) } else { ProgressView().frame(maxWidth: .infinity).padding(60) }
                }
                .padding(.top, 8).padding(.bottom, 60)
            }
            .background { AmbientBackground() }
            .navigationTitle("Suchen").navigationBarTitleDisplayMode(isSheet ? .inline : .large)
            .showcases(space)
            .toolbar { if isSheet { ToolbarItem(placement: .topBarTrailing) { Button("Fertig", systemImage: "xmark") { dismiss() } } } }
        }
        .searchable(text: $text, prompt: "Strand Sommer 2021")
        .onSubmit(of: .search) { model.search.remember(text) }
        .task(id: "\(text)#\(model.veilRevision)#\(model.people.relations.count)#\(model.search.skipped.count)") {
            #if DEBUG
            if text.isEmpty, let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-suche") { text = ProcessInfo.processInfo.arguments[i + 1]; return }
            #endif
            guard !trimmed.isEmpty else { result = nil; return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            isSearching = true
            let r = await model.find(text)
            if !Task.isCancelled { withAnimation(.smooth) { result = r; isSearching = false } }
        }
        .fullScreenCover(item: $opened) { PhotoViewer(assets: result?.assets ?? [], id: $0.id) }
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Vorschläge nur aus dem, was es in dieser Mediathek wirklich gibt.
    private var suggestions: [String] {
        let d = model.discover, year = d.years.first?.title ?? "2025"
        let names = model.people.visiblePersons.compactMap(\.name).prefix(3), places = d.places.map { $0.title.components(separatedBy: ",")[0] }.filter { !$0.isEmpty }.prefix(3)
        var out = names.map { "\($0) im Sommer" } + (names.count > 1 ? ["\(names[0]) ohne \(names[1])"] : []) + places.map { $0 }
        out += ["Sommer \(year)", "Letztes Jahr", "Weihnachten", "Videos", "Sonnenuntergang", "Schnee", "Tiere", "Favoriten"]
        return out
    }

    private var ideas: some View {
        VStack(alignment: .leading, spacing: 26) {
            Text("Suche nach Menschen, Orten, Zeiten und Dingen, auch alles zusammen.").font(.subheadline).foregroundStyle(.secondary).padding(.horizontal, 20)
            if !model.search.recent.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack { SectionTitle("Zuletzt gesucht"); Spacer(); Button("Löschen") { withAnimation { model.search.forget() } }.font(.subheadline).padding(.trailing, 20) }
                    ForEach(model.search.recent, id: \.self) { r in Button { text = r } label: { Label(r, systemImage: "clock").frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }.buttonStyle(.plain).padding(.horizontal, 20).padding(.vertical, 3) }
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle("Probier zum Beispiel")
                Flow(spacing: 10) {
                    ForEach(suggestions, id: \.self) { s in Button { text = s } label: { Text(s).font(.subheadline.weight(.medium)).padding(.horizontal, 16).padding(.vertical, 10) }.buttonStyle(PressStyle()).pane(touch: true) }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    @ViewBuilder private func found(_ r: SearchService.Result) -> some View {
        if !r.filter.terms.isEmpty {
            Flow(spacing: 8) {
                ForEach(r.filter.terms, id: \.self) { t in
                    Label(t.title, systemImage: t.symbol).font(.footnote.weight(.semibold)).foregroundStyle(.black).padding(.horizontal, 12).padding(.vertical, 7).background(Theme.gold, in: .capsule)
                }
            }
            .padding(.horizontal, 20)
        }
        if let slot = r.filter.slots.first { SlotQuestion(slot: slot) {}.id(slot.key) } else { hits(r) }
    }

    @ViewBuilder private func hits(_ r: SearchService.Result) -> some View {
        if !r.filter.unknown.isEmpty { Text("Nicht verstanden: " + r.filter.unknown.joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 20) }
        if r.assets.isEmpty {
            ContentUnavailableView("Nichts gefunden", systemImage: "magnifyingglass", description: Text(model.index.isWorking ? "Deine Fotos werden noch entdeckt. Versuche es später noch einmal." : "Versuche es mit weniger oder anderen Wörtern."))
        } else {
            HStack {
                Text("\(r.assets.count.formatted()) Treffer").font(.headline)
                Spacer()
                Button { model.search.remember(text); let t = trimmed; if isSheet { dismiss() }; Task { await model.play(.search(t), title: t) } } label: {
                    Label("Als Show", systemImage: model.tv == nil ? "play.fill" : "play.tv.fill").font(.headline).foregroundStyle(.black).padding(.horizontal, 6)
                }
                .glassButton(prominent: true).disabled(model.isPreparing)
            }
            .padding(.horizontal, 20)
            PhotoGrid(assets: Array(r.assets.reversed())) { model.search.remember(text); opened = Opened(id: $0.localIdentifier) }
        }
    }
}

/// Bricht Etiketten in Zeilen um.
struct Flow: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(subviews, proposal.width ?? 360).size }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, place(subviews, bounds.width).points) { v.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified) }
    }
    private func place(_ views: Subviews, _ width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var x = 0.0, y = 0.0, row = 0.0, out: [CGPoint] = []
        for v in views {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += row + spacing; row = 0 }
            out.append(CGPoint(x: x, y: y)); x += s.width + spacing; row = max(row, s.height)
        }
        return (out, CGSize(width: width, height: y + row))
    }
}

// MARK: Zahlen

struct NumbersView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let n = model.discover.numbers
        ScrollView {
            VStack(spacing: 16) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    fact(n.photos.formatted(), "Fotos", "photo.fill"); fact(n.videos.formatted(), "Videos", "video.fill")
                    fact(n.favorites.formatted(), "Favoriten", "heart.fill"); fact(model.people.persons.count.formatted(), "Menschen", "person.2.fill")
                    fact(n.placeCount.formatted(), "Orte", "mappin.and.ellipse"); fact(n.tripCount.formatted(), "Reisen", "airplane")
                }
                card("Bilder pro Jahr") {
                    Chart(n.perYear.sorted { $0.key < $1.key }, id: \.key) { BarMark(x: .value("Jahr", String($0.key)), y: .value("Bilder", $0.value)).foregroundStyle(Theme.gold).cornerRadius(4) }
                        .chartXAxis { AxisMarks(values: labelled(n.perYear.keys.sorted())) }.frame(height: 200)
                }
                card("Wann du fotografierst") {
                    Chart(0..<24, id: \.self) { h in AreaMark(x: .value("Uhrzeit", h), y: .value("Bilder", n.perHour[h] ?? 0)).foregroundStyle(LinearGradient(colors: [Theme.gold.opacity(0.8), Theme.gold.opacity(0.05)], startPoint: .top, endPoint: .bottom)).interpolationMethod(.monotone) }
                        .chartXAxis { AxisMarks(values: [0, 6, 12, 18]) { v in AxisGridLine(); AxisValueLabel("\(v.as(Int.self) ?? 0) Uhr") } }.chartXScale(domain: 0...23).frame(height: 160)
                }
                if let first = n.first { line("Dein ältestes Bild ist vom \(first.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "de_DE")))).", "clock.arrow.circlepath") }
                if n.kilometers > 100 { line("Am weitesten weg warst du rund \(Int(n.kilometers).formatted()) Kilometer von zu Hause.", "globe.europe.africa.fill") }
            }
            .padding(20)
        }
        .background { AmbientBackground() }.navigationTitle("In Zahlen")
    }

    /// Bei vielen Jahren nur jedes zweite oder dritte beschriften.
    private func labelled(_ years: [Int]) -> [String] { let step = max(1, years.count / 6); return years.enumerated().filter { $0.offset % step == 0 }.map { String($0.element) } }

    private func fact(_ value: String, _ title: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: symbol).foregroundStyle(Theme.gold)
            Text(value).font(.system(size: 32, weight: .semibold, design: .serif)).minimumScaleFactor(0.6).lineLimit(1)
            Text(title).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(18).pane(in: .rect(cornerRadius: 24)).accessibilityElement(children: .combine)
    }
    private func card<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 14) { Text(title).font(.headline); content() }.padding(18).pane(in: .rect(cornerRadius: 24))
    }
    private func line(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol).frame(maxWidth: .infinity, alignment: .leading).padding(18).pane(in: .rect(cornerRadius: 24))
    }
}

// MARK: Film

struct FilmView: View {
    @Environment(AppModel.self) private var model
    let title: String
    let assets: [PHAsset]
    @State private var count = 16
    @State private var track = Track.goldenestunde
    @State private var saved = false

    var body: some View {
        let film = model.film
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Label("Film erstellen", systemImage: "film.stack").font(.title2.weight(.semibold))
                switch film.state {
                case .idle:
                    Text("Aus den schönsten Bildern entsteht ein Film in Full HD mit Vorspann, sanften Bewegungen und Musik. Alles passiert auf deinem Gerät.").foregroundStyle(.secondary)
                    Stepper("\(count) Bilder, etwa \(Int(Double(count + 1) * 3.5)) Sekunden", value: $count, in: 6...60, step: 2)
                    Picker("Musik", selection: $track) { ForEach(Track.allCases) { Text($0.title).tag($0) } }.pickerStyle(.menu)
                    Button {
                        saved = false
                        film.start(title: title, subtitle: ShowEngine.describe(assets.compactMap(\.creationDate).sorted()), assets: assets, insights: model.index.insights, settings: model.show.settings, count: count, music: track)
                    } label: { Text("Los geht’s").font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 36) }.glassButton(prominent: true)
                case .working(let p):
                    ProgressView(value: p) { Text(p < 0.4 ? "Bilder werden gestaltet …" : p < 0.9 ? "Film wird geschnitten …" : "Musik kommt dazu …") } currentValueLabel: { Text("\(Int(p * 100)) %").monospacedDigit() }.tint(Theme.gold)
                    Text("Bitte lass die App dabei geöffnet.").font(.footnote).foregroundStyle(.secondary)
                    Button("Abbrechen", role: .cancel) { film.cancel() }.glassButton()
                case .done(let url):
                    Label("Dein Film ist fertig", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.gold).font(.headline)
                    HStack(spacing: 12) {
                        ShareLink(item: url) { Label("Teilen", systemImage: "square.and.arrow.up").foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 34) }.glassButton(prominent: true)
                        Button { Task { saved = (try? await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url) }) != nil } } label: { Label(saved ? "Gesichert" : "In Fotos sichern", systemImage: saved ? "checkmark" : "square.and.arrow.down").frame(maxWidth: .infinity).frame(height: 34) }.glassButton().disabled(saved)
                    }
                    Button("Neuen Film erstellen") { film.cancel() }
                case .failed(let message):
                    Text(message).foregroundStyle(.secondary)
                    Button("Noch einmal") { film.cancel() }.glassButton()
                }
            }
            .padding(28).frame(maxWidth: .infinity, alignment: .leading)
        }
        .preferredColorScheme(.dark)
    }
}
