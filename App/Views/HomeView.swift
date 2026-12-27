import MapKit
import Photos
import PhotosUI
import SwiftUI

struct MainView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            Tab("Heute", systemImage: "sparkles", value: AppModel.Tab.today) { TodayView() }
            Tab("Personen", systemImage: "person.2.fill", value: AppModel.Tab.people) { PeopleView() }
            Tab("Entdecken", systemImage: "square.grid.2x2.fill", value: AppModel.Tab.discover) { DiscoverView() }
            Tab("Einstellungen", systemImage: "slider.horizontal.3", value: AppModel.Tab.settings) { SettingsView() }
            Tab("Suchen", systemImage: "magnifyingglass", value: AppModel.Tab.search, role: .search) { SearchView() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: isRemoteHidden || ProgressPill.isNeeded(model)) { if isRemoteHidden { NowPlayingPill() } else { ProgressPill() } }
        .confirmationDialog(model.choice?.title ?? "", isPresented: Binding(get: { model.choice != nil }, set: { if !$0 { model.choice = nil } }), titleVisibility: .visible, presenting: model.choice) { c in
            Button("Weiterschauen") { Task { await model.play(c.source, title: c.title) } }
            Button("Von vorne beginnen") { Task { await model.play(c.source, title: c.title, fresh: true) } }
            Button("Abbrechen", role: .cancel) {}
        } message: { c in
            if let s = model.show.sessions.session(for: c.source) { Text("Du hast \(s.seen.count.formatted()) von \(s.total.formatted()) Bildern gesehen.") }
        }
        .task(id: model.index.revision) {
            guard model.index.isLoaded else { return }
            await model.refreshDiscover()
            model.muse.think(model)
        }
    }

    private var isRemoteHidden: Bool { model.show.isActive && model.isRemoteHidden }
}

/// Was gerade auf dem Fernseher läuft, während du in der App stöberst.
struct NowPlayingPill: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let show = model.show
        HStack(spacing: 12) {
            if let item = show.current?.items.first { PhotoCell(item: item, size: CGSize(width: 34, height: 34), radius: 8, zoom: 1) } else { Image(systemName: "play.tv.fill").foregroundStyle(Theme.gold) }
            VStack(alignment: .leading, spacing: 1) {
                Text(show.current?.label.text ?? "").font(.footnote.weight(.semibold))
                Text("Auf dem Fernseher").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button { show.togglePause() } label: { Image(systemName: show.isPaused ? "play.fill" : "pause.fill").frame(width: 32, height: 32) }.accessibilityLabel(show.isPaused ? "Weiter" : "Pause")
            Button { show.next() } label: { Image(systemName: "forward.fill").frame(width: 32, height: 32) }.accessibilityLabel("Nächste Folie")
        }
        .buttonStyle(.plain).lineLimit(1).padding(.horizontal, 14).contentShape(.rect)
        .onTapGesture { withAnimation(.smooth) { model.isRemoteHidden = false } }
    }
}

// MARK: Heute

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var showAirPlay = false
    @State private var showWish = false
    @Namespace private var space
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 36) {
                    hero
                    if model.access == .limited { limitedHint }
                    wishCard
                    if !model.show.sessions.sessions.isEmpty { continueRow }
                    if !model.search.wishes.isEmpty { wishRow }
                    if !model.muse.ideas.isEmpty { ideaRow }
                    programs
                    mediaRow
                    peopleRow
                    let trips = model.discover.trips.filter { !$0.title.isEmpty }
                    if !trips.isEmpty { trip(trips) }
                    if !model.discover.topics.isEmpty { row("Deine Themen", model.discover.topics) }
                    let places = model.discover.places.filter { !$0.title.isEmpty }
                    if !places.isEmpty { row("Orte, an denen ihr wart", Array(places.prefix(10))) }
                    if !model.discover.years.isEmpty { row("Jahr für Jahr", model.discover.years) }
                    if model.discover.numbers.photos > 0 { numbers }
                }
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .top)
            .background { AmbientBackground() }
            .showcases(space)
            .navigationDestination(for: String.self) { _ in NumbersView() }
            #if DEBUG
            .task {
                if ProcessInfo.processInfo.arguments.contains("-wunsch") { try? await Task.sleep(for: .seconds(2)); showWish = true }
                if ProcessInfo.processInfo.arguments.contains("-sammlung") { try? await Task.sleep(for: .seconds(2)); path.append(Showcase(source: .all, title: "Alle Momente")) }
                if ProcessInfo.processInfo.arguments.contains("-zahlen") { try? await Task.sleep(for: .seconds(4)); path.append("zahlen") }
            }
            #endif
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAirPlay = true } label: { Image(systemName: model.tv == nil ? "airplay.video" : "tv.badge.checkmark") }.accessibilityLabel("Fernseher verbinden")
                }
            }
        }
        .sheet(isPresented: $showWish) { WishView() }
        .sheet(isPresented: $showAirPlay) { AirPlayView().presentationDetents([.medium, .large]) }
    }

    private var hero: some View {
        let pick = model.discover.highlight
        return ZStack(alignment: .bottomLeading) {
            Group {
                if let cover = pick?.cover { AssetImage(asset: cover, pixel: 1600).id(cover.localIdentifier) } else { HeroCarousel(assets: model.discover.hero) }
            }
            .mask { Theme.fade }
            .visualEffect { v, g in
                // Zieht man die Seite nach unten, wächst das Titelbild mit.
                let pull = max(0, g.frame(in: .scrollView).minY)
                return v.scaleEffect(1 + pull / max(1, g.size.height), anchor: .bottom)
            }
            LinearGradient(stops: [.init(color: .black.opacity(0.4), location: 0), .init(color: .clear, location: 0.28), .init(color: .clear, location: 0.45), .init(color: .black.opacity(0.88), location: 1)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false).mask { Theme.fade }
            VStack(alignment: .leading, spacing: 14) {
                Text(pick == nil ? greeting : model.discover.today != nil ? "An diesem Tag" : "Heute für dich").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.gold)
                Text(pick.map { model.discover.today != nil ? "Vor Jahren, genau heute" : $0.title } ?? "Schöne Momente").font(.system(size: 44, weight: .semibold, design: .serif)).minimumScaleFactor(0.6).lineLimit(2)
                HStack(spacing: 12) {
                    Button { if let pick { model.open(pick.source, title: pick.title) } else { model.open(.all, title: "Alle Momente") } } label: {
                        Label(model.tv == nil ? "Abspielen" : "Auf dem Fernseher", systemImage: model.tv == nil ? "play.fill" : "play.tv.fill").font(.headline).foregroundStyle(.black).padding(.horizontal, 10).frame(height: 32)
                    }
                    .glassButton(prominent: true)
                    Button { model.surprise() } label: { Label("Überraschen", systemImage: "dice.fill").font(.headline).padding(.horizontal, 4).frame(height: 32) }.glassButton()
                }
                .disabled(model.isPreparing)
            }
            .foregroundStyle(.white).shadow(color: .black.opacity(0.35), radius: 10).padding(22)
        }
        .containerRelativeFrame(.vertical) { h, _ in min(680, h * 0.68) }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) { case 5..<11: "Guten Morgen"; case 11..<17: "Schön, dass du da bist"; case 17..<23: "Guten Abend"; default: "Gute Nacht" }
    }

    private var wishCard: some View {
        Button { showWish = true } label: {
            HStack(spacing: 16) {
                Image(systemName: "sparkles").font(.title2).foregroundStyle(.black).frame(width: 48, height: 48).background(Theme.gold, in: .circle).symbolEffect(.breathe, isActive: Look.shared.motion == .full)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Beschreib deinen Moment").font(.system(.headline, design: .serif))
                    Text("„Ich und meine Mama im Sommer“").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(16).contentShape(.rect)
        }
        .buttonStyle(PressStyle()).pane(in: .rect(cornerRadius: 28), touch: true).padding(.horizontal, 20)
    }

    private var wishRow: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Deine Momente", "Von dir beschrieben. Neue Bilder kommen von selbst dazu.")
            ScrollView(.horizontal) { LazyHStack(spacing: 14) { ForEach(model.search.wishes) { WishCard(wish: $0, space: space) } }.padding(.horizontal, 20) }.scrollIndicators(.hidden)
        }
    }

    private var ideaRow: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Für heute ausgedacht", "Jeden Tag neu, nur aus deinen eigenen Bildern.")
            ScrollView(.horizontal) { LazyHStack(spacing: 14) { ForEach(model.muse.ideas) { IdeaCard(idea: $0, space: space) } }.padding(.horizontal, 20) }.scrollIndicators(.hidden)
        }
    }

    /// Eigene Shows nur mit bewegten Bildern.
    private var mediaRow: some View {
        HStack(spacing: 12) {
            ForEach(["Live-Fotos", "Videos"], id: \.self) { title in
                NavigationLink(value: Showcase(source: .search(title), title: title, origin: "bewegt")) {
                    Label(title, systemImage: title == "Videos" ? "video.fill" : "livephoto").font(.system(.headline, design: .serif)).frame(maxWidth: .infinity).frame(height: 58).contentShape(.rect)
                }
                .buttonStyle(PressStyle()).pane(in: .rect(cornerRadius: 22), touch: true)
            }
        }
        .padding(.horizontal, 20)
    }

    private var limitedHint: some View {
        Label("Die App sieht nur einzelne freigegebene Fotos. Erlaube in den iOS-Einstellungen den Zugriff auf alle Fotos.", systemImage: "exclamationmark.triangle")
            .font(.footnote).padding(16).pane(in: .rect(cornerRadius: 20)).padding(.horizontal, 20)
    }

    private var continueRow: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Weiterschauen")
            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    ForEach(model.show.sessions.sessions) { s in
                        Button { Task { await model.play(s.source, title: s.title) } } label: { SessionCard(session: s) }.buttonStyle(PressStyle())
                            .contextMenu {
                                Button("Weiterschauen", systemImage: "play") { Task { await model.play(s.source, title: s.title) } }
                                Button("Von vorne beginnen", systemImage: "arrow.counterclockwise") { Task { await model.play(s.source, title: s.title, fresh: true) } }
                                Button("Entfernen", systemImage: "trash", role: .destructive) { withAnimation { model.show.sessions.remove(s.id) } }
                            }
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var programs: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Wonach ist euch heute?")
            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    ForEach(Program.allCases) { p in
                        Button { Task { await model.play(.all, title: p.title, program: p) } } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Image(systemName: p.symbol).font(.title2).frame(height: 30)
                                Spacer()
                                Text(p.title).font(.system(.headline, design: .serif))
                                Text(p.detail).font(.caption).opacity(0.85).lineLimit(2).multilineTextAlignment(.leading)
                            }
                            .foregroundStyle(.white).padding(16).frame(width: 164, height: 150, alignment: .leading)
                            .background(LinearGradient(colors: p.colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 28, style: .continuous))
                            .overlay { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(LinearGradient(colors: [.white.opacity(0.4), .white.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing)) }
                        }
                        .buttonStyle(PressStyle()).disabled(model.isPreparing)
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }

    @ViewBuilder private var peopleRow: some View {
        let persons = model.people.visiblePersons.prefix(12)
        if !persons.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle("Deine Menschen")
                ScrollView(.horizontal) {
                    HStack(spacing: 18) {
                        ForEach(persons) { p in
                            NavigationLink(value: Showcase(source: .people([p.id], together: false), title: p.name ?? "Ein Lieblingsmensch", origin: "heute")) { PersonBadge(person: p, isOn: false, size: 82) }
                                .buttonStyle(PressStyle()).task { await model.people.loadPortrait(p) }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func trip(_ list: [Discover.Collection]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Eure Reisen", "Von selbst erkannt aus Orten und Tagen.")
            ScrollView(.horizontal) {
                LazyHStack(spacing: 14) { ForEach(list) { CollectionLink(collection: $0, space: space, origin: "reise", width: 286, height: 196) } }.scrollTargetLayout().padding(.horizontal, 20)
            }
            .scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden)
        }
    }

    private func row(_ title: String, _ list: [Discover.Collection]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title)
            ScrollView(.horizontal) { LazyHStack(spacing: 14) { ForEach(list) { CollectionLink(collection: $0, space: space, origin: title) } }.padding(.horizontal, 20) }.scrollIndicators(.hidden)
        }
    }

    private var numbers: some View {
        NavigationLink(value: "zahlen") {
            HStack(spacing: 16) {
                Image(systemName: "chart.bar.xaxis").font(.title2).foregroundStyle(Theme.gold)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Deine Mediathek in Zahlen").font(.headline)
                    Text("\(model.discover.numbers.photos.formatted()) Fotos, \(model.discover.numbers.videos.formatted()) Videos").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(20).pane(in: .rect(cornerRadius: 26), touch: true)
        }
        .buttonStyle(.plain).padding(.horizontal, 20)
    }
}

struct CollectionLink: View {
    let collection: Discover.Collection
    let space: Namespace.ID
    let origin: String
    var width: CGFloat? = 168
    var height: CGFloat = 214
    var body: some View {
        let target = Showcase(source: collection.source, title: collection.title, origin: origin)
        NavigationLink(value: target) {
            CoverCard(title: collection.title.isEmpty ? "Ort wird bestimmt …" : collection.title, detail: "\(collection.count.formatted()) Bilder", symbol: collection.symbol, asset: collection.cover, width: width, height: height)
        }
        .buttonStyle(PressStyle()).matchedTransitionSource(id: target, in: space)
    }
}

private struct WishCard: View {
    let wish: Wish
    let space: Namespace.ID
    @Environment(AppModel.self) private var model
    @State private var assets: [PHAsset] = []
    var body: some View {
        let target = Showcase(source: .wish(wish.id), title: wish.title, origin: "wunsch")
        NavigationLink(value: target) { CoverCard(title: wish.title, detail: "\(assets.count.formatted()) Bilder", symbol: "sparkles", asset: assets.max { score($0) < score($1) }, width: 220, height: 214) }
            .buttonStyle(PressStyle()).matchedTransitionSource(id: target, in: space)
            .contextMenu { Button("Abspielen", systemImage: "play") { model.open(.wish(wish.id), title: wish.title) }; Button("Löschen", systemImage: "trash", role: .destructive) { withAnimation { model.search.remove(wish) } } }
            .task(id: "\(model.veilRevision)-\(model.index.revision)-\(wish.liked.count)-\(wish.disliked.count)") { assets = await model.assets(of: .wish(wish.id)).assets }
    }
    private func score(_ a: PHAsset) -> Float { model.index.insights[a.localIdentifier]?.score ?? 0 }
}

private struct IdeaCard: View {
    let idea: Muse.Idea
    let space: Namespace.ID
    @Environment(AppModel.self) private var model
    @State private var cover: PHAsset?
    var body: some View {
        let target = Showcase(source: .search(idea.text), title: idea.title, origin: "idee")
        NavigationLink(value: target) { CoverCard(title: idea.title, detail: "\(idea.count.formatted()) Bilder", symbol: idea.symbol, asset: cover, width: 190, height: 236) }
            .buttonStyle(PressStyle()).matchedTransitionSource(id: target, in: space)
            .contextMenu { Button("Abspielen", systemImage: "play") { model.open(.search(idea.text), title: idea.title) }; Button("Dauerhaft merken", systemImage: "bookmark") { model.search.keep(Wish(text: idea.text, title: idea.title)) } }
            .task(id: "\(idea.cover ?? "")\(model.veilRevision)") { cover = await PhotoLibrary.assets(ids: [idea.cover].compactMap { $0 }).first(where: model.allows) }
    }
}

private struct SessionCard: View {
    let session: ShowSession
    @Environment(AppModel.self) private var model
    @State private var cover: PHAsset?
    var body: some View {
        CoverCard(title: session.title, detail: "\(session.seen.count.formatted()) von \(session.total.formatted()) gesehen", symbol: "play.circle.fill", asset: cover, width: 250, height: 164, progress: session.fraction)
            .task(id: "\(session.last.first ?? "")\(model.veilRevision)") { cover = await PhotoLibrary.assets(ids: session.last).first(where: model.allows) }
    }
}

// MARK: Personen

struct PeopleView: View {
    @Environment(AppModel.self) private var model
    @State private var renaming: Person?
    @State private var newName = ""
    @State private var showHidden = false

    var body: some View {
        let store = model.people
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Tippe auf ein oder mehrere Gesichter. Halte eines gedrückt, um ihm einen Namen oder eine Rolle wie „Mama“ zu geben.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if !store.persons.isEmpty { filters }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 14)], spacing: 22) {
                        ForEach(store.visiblePersons) { person in
                            PersonBadge(person: person, isOn: store.selection.contains(person.id))
                                .onTapGesture { withAnimation(.bouncy) { if store.selection.contains(person.id) { store.selection.remove(person.id) } else { store.selection.insert(person.id) } } }
                                .contextMenu {
                                    Button("Name ändern", systemImage: "pencil") { newName = person.name ?? ""; renaming = person }
                                    Button(store.me == person.id ? "Das bin doch nicht ich" : "Das bin ich", systemImage: "person.crop.circle.badge.checkmark") { store.me = store.me == person.id ? nil : person.id }
                                    Menu("Das ist …", systemImage: "figure.2.and.child.holdinghands") {
                                        ForEach(Relation.choices, id: \.key) { r in
                                            let isIt = store.relations[r.key] == [person.id]
                                            Button { store.relate(r.key, to: isIt ? [] : [person.id]) } label: { if isIt { Label(r.title, systemImage: "checkmark") } else { Text(r.title) } }
                                        }
                                    }
                                    Button("Nie zeigen", systemImage: "eye.slash", role: .destructive) { withAnimation { store.setHidden(person, true) } }
                                    Button("Sofort abspielen", systemImage: "play") { Task { await model.play(.people([person.id], together: false), title: person.name ?? "Ein Lieblingsmensch") } }
                                }
                                .task { await store.loadPortrait(person) }
                        }
                    }
                    .sensoryFeedback(.selection, trigger: store.selection)
                    if store.persons.isEmpty { empty }
                }
                .padding(.horizontal, 20).padding(.bottom, 120)
            }
            .background { AmbientBackground() }
            .navigationTitle("Personen")
            .sheet(isPresented: $showHidden) { HiddenPeopleView(isSheet: true) }
            .safeAreaInset(edge: .bottom) { if !store.selectedPersons.isEmpty { startBar.transition(.move(edge: .bottom).combined(with: .opacity)) } }
            .animation(.smooth, value: store.selection.isEmpty)
        }
        .alert("Wer ist das?", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { person in
            TextField("Name", text: $newName)
            Button("Sichern") { store.rename(person.id, to: newName) }
            Button("Abbrechen", role: .cancel) {}
        }
    }

    private var filters: some View {
        let store = model.people, count = store.hiddenPersons.count
        return VStack(spacing: 14) {
            if store.selection.count > 1 {
                Picker("Auswahl", selection: Bindable(model).together) { Text("Alle Bilder von ihnen").tag(false); Text("Nur gemeinsame").tag(true) }.pickerStyle(.segmented)
            }
            if !store.selection.isEmpty {
                Toggle(isOn: Bindable(model).solo) { Label("Sonst niemand im Bild", systemImage: store.selection.count == 1 ? "person.fill" : "person.2.fill") }
                Divider()
            }
            Button { showHidden = true } label: {
                HStack {
                    Label(count == 0 ? "Personen ausblenden" : count == 1 ? "1 Person ausgeblendet" : "\(count) Personen ausgeblendet", systemImage: "eye.slash.fill")
                    Spacer()
                    HStack(spacing: -10) { ForEach(store.hiddenPersons.prefix(4)) { p in if let i = store.portraits[p.id] { Image(uiImage: i).resizable().scaledToFill().frame(width: 30, height: 30).clipShape(.circle).overlay { Circle().strokeBorder(.black.opacity(0.5), lineWidth: 1.5) } } } }
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(18).pane(in: .rect(cornerRadius: 24))
        .animation(.smooth, value: store.selection.isEmpty)
    }

    @ViewBuilder private var empty: some View {
        if case .failed(let message) = model.index.state {
            ContentUnavailableView {
                Label("Die Gesichtsanalyse ist hier nicht möglich", systemImage: "person.crop.circle.badge.exclamationmark")
            } description: { Text("Unter Entdecken kannst du Bilder selbst wählen. In der Fotoauswahl von Apple lässt sich nach Personen suchen.\n\n\(message)") } actions: {
                Button("Erneut versuchen") { model.index.resumeIfNeeded() }.glassButton()
            }
        } else if model.index.isWorking || model.people.phase != .ready {
            ContentUnavailableView("Gesichter werden gesucht", systemImage: "person.2.crop.square.stack", description: Text("Die ersten erscheinen nach wenigen Minuten. Du kannst die App dabei ganz normal benutzen."))
        } else {
            ContentUnavailableView("Noch keine Personen", systemImage: "person.2", description: Text("Hier erscheinen Menschen, die auf mindestens drei Fotos zu sehen sind."))
        }
    }

    private var startBar: some View {
        Button { model.open(model.peopleSource, title: model.peopleTitle) } label: {
            HStack(spacing: 12) {
                if model.isPreparing { ProgressView().tint(.black) } else { Image(systemName: model.tv == nil ? "play.fill" : "play.tv.fill") }
                Text("Momente mit \(model.people.selectedPersons.count == 1 && model.people.selectedPersons[0].name == nil ? "diesem Menschen" : model.peopleTitle)").lineLimit(1).minimumScaleFactor(0.7)
            }
            .font(.title3.weight(.semibold)).foregroundStyle(.black).frame(height: 38).frame(maxWidth: 460)
        }
        .glassButton(prominent: true).buttonBorderShape(.capsule).controlSize(.large)
        .disabled(model.isPreparing).padding(.horizontal, 20).padding(.bottom, 8)
    }
}

/// Auswahl der Menschen, die nirgends auftauchen sollen.
struct HiddenPeopleView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var isSheet = false

    var body: some View {
        if isSheet {
            NavigationStack { content.toolbar { Button("Fertig", systemImage: "checkmark") { dismiss() } } }.preferredColorScheme(.dark)
        } else { content }
    }

    private var content: some View {
        let store = model.people
        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Tippe an, wer nie zu sehen sein soll. Jedes Bild mit diesem Menschen verschwindet aus Shows, Suche, Titelbildern, Filmen und Erinnerungen, auch wenn deine Lieblingsmenschen mit darauf sind.").font(.subheadline).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Besonders streng", isOn: Bindable(store).isStrict)
                    Text("Lässt auch Bilder weg, auf denen ein Gesicht nicht zugeordnet werden konnte. Dadurch werden es weniger Bilder.").font(.footnote).foregroundStyle(.secondary)
                }
                .padding(18).pane(in: .rect(cornerRadius: 24))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 14)], spacing: 22) {
                    ForEach(store.persons) { p in
                        Button { withAnimation(.bouncy) { store.setHidden(p, !store.isHidden(p)) } } label: { PersonBadge(person: p, isOn: false, isHidden: store.isHidden(p)) }
                            .buttonStyle(PressStyle()).task { await store.loadPortrait(p) }
                    }
                }
                .sensoryFeedback(.selection, trigger: store.hidden)
                if store.persons.isEmpty { ContentUnavailableView("Noch keine Personen", systemImage: "person.2", description: Text("Sobald Gesichter gefunden sind, kannst du hier auswählen.")) }
                Text("Von hinten, stark verdeckt oder sehr klein erkennt keine Gesichtserkennung jeden. Rutscht doch einmal ein Bild durch, wähle in der Show „Nicht mehr zeigen“.").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .background { AmbientBackground() }
        .navigationTitle("Nie zeigen").navigationBarTitleDisplayMode(.inline)
    }
}

struct PersonBadge: View {
    @Environment(AppModel.self) private var model
    let person: Person
    let isOn: Bool
    var isHidden = false
    var size: CGFloat = 96

    var body: some View {
        VStack(spacing: 9) {
            ZStack {
                Circle().fill(.white.opacity(0.08))
                if let image = model.people.portraits[person.id] { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) }
                else { Image(systemName: "person.fill").font(.largeTitle).foregroundStyle(.tertiary) }
            }
            .saturation(isHidden ? 0 : 1).opacity(isHidden ? 0.35 : 1)
            .frame(width: size, height: size).clipShape(.circle)
            .overlay { if isHidden { Image(systemName: "eye.slash.fill").font(.title).foregroundStyle(.white).shadow(radius: 4).transition(.scale) } }
            .overlay { Circle().strokeBorder(isOn ? Theme.gold : .white.opacity(0.18), lineWidth: isOn ? 4 : 1) }
            .overlay(alignment: .bottomTrailing) {
                if isOn { Image(systemName: "checkmark.circle.fill").font(.title2).symbolRenderingMode(.palette).foregroundStyle(.black, Theme.gold).transition(.scale) }
            }
            .shadow(color: isOn ? Theme.gold.opacity(0.45) : .clear, radius: 16)
            .scaleEffect(isOn ? 1.04 : 1)
            VStack(spacing: 2) {
                Text(person.name ?? model.people.role(of: person.id) ?? "Unbenannt").font(.subheadline.weight(.medium)).foregroundStyle(person.name == nil && model.people.role(of: person.id) == nil ? .secondary : .primary).lineLimit(1)
                Text("\(person.count.formatted()) Bilder").font(.caption).foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine).accessibilityValue(isHidden ? "Ausgeblendet" : "")
        .accessibilityAddTraits(isOn || isHidden ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: Entdecken

struct DiscoverView: View {
    @Environment(AppModel.self) private var model
    @State private var showPicker = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @Namespace private var space
    private let columns = [GridItem(.adaptive(minimum: 155), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 34) {
                    GlassEffectContainer(spacing: 12) {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                            NavigationLink(value: Showcase(source: .favorites, title: "Lieblingsbilder", origin: "kachel")) { tile("Favoriten", "heart.fill") }
                            NavigationLink(value: Showcase(source: .search("Videos"), title: "Videos", origin: "kachel")) { tile("Videos", "video.fill") }
                            NavigationLink { AlbumList() } label: { tile("Alben", "rectangle.stack.fill") }
                            Button { showPicker = true } label: { tile("Selbst wählen", "hand.tap.fill") }
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 20)
                    if !model.discover.places.isEmpty { places }
                    if !model.discover.trips.isEmpty { grid("Reisen", model.discover.trips) }
                    if !model.discover.topics.isEmpty { grid("Themen", model.discover.topics) } else if model.index.isWorking {
                        SectionTitle("Themen", "Entstehen von selbst, während deine Fotos entdeckt werden.")
                    }
                    if !model.discover.years.isEmpty { grid("Jahre", model.discover.years) }
                }
                .padding(.top, 8).padding(.bottom, 40)
            }
            .background { AmbientBackground() }
            .navigationTitle("Entdecken")
            .showcases(space)
        }
        .photosPicker(isPresented: $showPicker, selection: $pickerItems, maxSelectionCount: nil, matching: .any(of: [.images, .videos]), photoLibrary: .shared())
        .onChange(of: pickerItems) {
            let ids = pickerItems.compactMap(\.itemIdentifier)
            guard !ids.isEmpty else { return }
            pickerItems = []
            Task { await model.play(.picked(ids), title: "Eigene Auswahl") }
        }
    }

    private func tile(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 10) { Image(systemName: symbol).foregroundStyle(Theme.gold); Text(title).lineLimit(1).minimumScaleFactor(0.7); Spacer(minLength: 0) }
            .font(.headline).padding(.horizontal, 16).frame(maxWidth: .infinity).frame(height: 56).pane(in: .rect(cornerRadius: 22), touch: true)
    }

    private func grid(_ title: String, _ list: [Discover.Collection]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title)
            LazyVGrid(columns: columns, spacing: 14) { ForEach(list) { CollectionLink(collection: $0, space: space, origin: title, width: nil) } }.padding(.horizontal, 20)
        }
    }

    private var places: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Orte", "Tippe auf ein Bild auf der Karte.")
            Map(interactionModes: [.pan, .zoom]) {
                ForEach(model.discover.places) { p in
                    if let c = p.coordinate {
                        Annotation(p.title.components(separatedBy: ",")[0], coordinate: c) {
                            NavigationLink(value: Showcase(source: p.source, title: p.title, origin: "karte")) {
                                AssetImage(asset: p.cover, pixel: 200).frame(width: 52, height: 52).clipShape(.circle).overlay { Circle().strokeBorder(.white, lineWidth: 2.5) }.shadow(radius: 5)
                            }
                            .buttonStyle(PressStyle()).accessibilityLabel(p.title)
                        }
                    }
                }
            }
            .mapStyle(.imagery(elevation: .realistic))
            .frame(height: 340).clipShape(.rect(cornerRadius: 30, style: .continuous)).padding(.horizontal, 20)
            ScrollView(.horizontal) { LazyHStack(spacing: 14) { ForEach(model.discover.places) { CollectionLink(collection: $0, space: space, origin: "orte") } }.padding(.horizontal, 20) }.scrollIndicators(.hidden)
        }
    }
}

struct AlbumList: View {
    @State private var albums: [PhotoLibrary.Album]?

    var body: some View {
        List(albums ?? []) { album in
            NavigationLink(value: Showcase(source: .album(album.id), title: album.title, origin: "album")) { LabeledContent(album.title, value: album.count.formatted()) }
        }
        .overlay { if albums == nil { ProgressView() } }
        .scrollContentBackground(.hidden).background { AmbientBackground() }
        .navigationTitle("Alben").navigationBarTitleDisplayMode(.inline)
        .task { albums = await PhotoLibrary.albums() }
    }
}

// MARK: Begrüßung und Fernseher

struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            AmbientBackground()
            VStack(spacing: 22) {
                Spacer()
                Image(systemName: "photo.stack.fill").font(.system(size: 70, weight: .light)).foregroundStyle(Theme.gold)
                Text("Schöne Momente").font(.system(size: 42, weight: .semibold, design: .serif)).minimumScaleFactor(0.7).lineLimit(1)
                Text("Deine liebsten Menschen, eure Orte und kleine Filmmomente, als endlose Show auf dem iPhone oder groß auf dem Fernseher.")
                    .font(.title3).multilineTextAlignment(.center).foregroundStyle(.secondary)
                Spacer()
                Label("Deine Fotos bleiben auf deinem Gerät.", systemImage: "lock.fill").font(.footnote).foregroundStyle(.secondary)
                Button {
                    if model.access == .notDetermined { Task { await model.requestAccess() } } else if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Text(model.access == .notDetermined ? "Fotos freigeben" : "Zugriff in den Einstellungen erlauben")
                        .font(.title3.weight(.semibold)).foregroundStyle(.black).frame(maxWidth: 420).frame(height: 38)
                }
                .glassButton(prominent: true).controlSize(.large)
            }
            .padding(28)
        }
    }
}

struct AirPlayView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Label(model.tv == nil ? "Fernseher verbinden" : "Fernseher verbunden", systemImage: model.tv == nil ? "airplay.video" : "checkmark.circle.fill").font(.title2.weight(.semibold))
                if let tv = model.tv {
                    Text("\(Int(tv.width)) × \(Int(tv.height)) Bildpunkte. Die Show füllt den ganzen Fernseher, dein iPhone wird zur Fernbedienung.").foregroundStyle(.secondary)
                } else {
                    step(1, "Öffne das Kontrollzentrum: vom rechten oberen Rand nach unten wischen.")
                    step(2, "Tippe auf „Bildschirmsynchronisierung“ und wähle Apple TV oder deinen AirPlay-Fernseher.")
                    step(3, "Kehre hierher zurück. Der Fernseher zeigt die Show randlos im Querformat, nicht dein iPhone-Display.")
                    Text("Solange du die App geöffnet lässt, ist die Show am schönsten. Verlässt du sie, übernimmt nach kurzer Vorbereitung ein fertiger Film. Mit dem Mond-Knopf wird das iPhone-Display dunkel, während der Fernseher weiterläuft. Ein USB-C-auf-HDMI-Kabel geht ebenfalls.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(28).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(n)").font(.headline).foregroundStyle(.black).frame(width: 30, height: 30).background(Theme.gold, in: .circle)
            Text(text).padding(.top, 4)
        }
    }
}
