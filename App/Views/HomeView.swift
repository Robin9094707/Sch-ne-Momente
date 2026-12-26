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
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: ProgressPill.isNeeded(model)) { ProgressPill() }
        .confirmationDialog(model.choice?.title ?? "", isPresented: Binding(get: { model.choice != nil }, set: { if !$0 { model.choice = nil } }), titleVisibility: .visible, presenting: model.choice) { c in
            Button("Weiterschauen") { Task { await model.play(c.source, title: c.title) } }
            Button("Von vorne beginnen") { Task { await model.play(c.source, title: c.title, fresh: true) } }
            Button("Abbrechen", role: .cancel) {}
        } message: { c in
            if let s = model.show.sessions.session(for: c.source) { Text("Du hast \(s.seen.count.formatted()) von \(s.total.formatted()) Bildern gesehen.") }
        }
        .task(id: model.index.revision) {
            guard model.index.isLoaded else { return }
            await model.discover.refresh(model.index.insights)
        }
    }
}

// MARK: Heute

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var showAirPlay = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 34) {
                    hero
                    if model.access == .limited { limitedHint }
                    if !model.show.sessions.sessions.isEmpty { continueRow }
                    peopleRow
                    if let today = model.discover.today { todayCard(today) }
                    if !model.discover.topics.isEmpty { row("Deine Themen", model.discover.topics) }
                    let places = model.discover.places.filter { !$0.title.isEmpty }
                    if !places.isEmpty { row("Orte, an denen ihr wart", Array(places.prefix(10))) }
                    if !model.discover.years.isEmpty { row("Jahr für Jahr", model.discover.years) }
                }
                .padding(.bottom, 40)
            }
            .ignoresSafeArea(edges: .top)
            .background { AmbientBackground() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAirPlay = true } label: { Image(systemName: model.tv == nil ? "airplay.video" : "tv.badge.checkmark") }.accessibilityLabel("Fernseher verbinden")
                }
            }
        }
        .sheet(isPresented: $showAirPlay) { AirPlayView().presentationDetents([.medium, .large]) }
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            HeroCarousel(assets: model.discover.hero)
            LinearGradient(stops: [.init(color: .black.opacity(0.35), location: 0), .init(color: .clear, location: 0.3), .init(color: .black.opacity(0.8), location: 1)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 14) {
                Text(greeting).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.gold)
                Text("Schöne Momente").font(.system(size: 42, weight: .semibold, design: .serif)).minimumScaleFactor(0.7).lineLimit(1)
                HStack(spacing: 12) {
                    Button { model.open(.all, title: "Alle Momente") } label: {
                        Label(model.tv == nil ? "Abspielen" : "Auf dem Fernseher", systemImage: model.tv == nil ? "play.fill" : "play.tv.fill").font(.headline).foregroundStyle(.black).padding(.horizontal, 10).frame(height: 30)
                    }
                    .buttonStyle(.glassProminent)
                    Button { model.open(.favorites, title: "Lieblingsbilder") } label: { Label("Favoriten", systemImage: "heart.fill").font(.headline).padding(.horizontal, 4).frame(height: 30) }.buttonStyle(.glass)
                }
                .disabled(model.isPreparing)
            }
            .foregroundStyle(.white).padding(22)
        }
        .containerRelativeFrame(.vertical) { h, _ in min(620, h * 0.62) }
        .clipShape(.rect(bottomLeadingRadius: 36, bottomTrailingRadius: 36, style: .continuous))
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) { case 5..<11: "Guten Morgen"; case 11..<17: "Schön, dass du da bist"; case 17..<23: "Guten Abend"; default: "Gute Nacht" }
    }

    private var limitedHint: some View {
        Label("Die App sieht nur einzelne freigegebene Fotos. Erlaube in den iOS-Einstellungen den Zugriff auf alle Fotos.", systemImage: "exclamationmark.triangle")
            .font(.footnote).padding(16).glassEffect(.regular, in: .rect(cornerRadius: 20)).padding(.horizontal, 20)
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

    @ViewBuilder private var peopleRow: some View {
        let persons = model.people.persons.prefix(12)
        if !persons.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle("Deine Menschen")
                ScrollView(.horizontal) {
                    HStack(spacing: 18) {
                        ForEach(persons) { p in
                            Button { model.open(.people([p.id], together: false), title: p.name ?? "Ein Lieblingsmensch") } label: { PersonBadge(person: p, isOn: false, size: 82) }
                                .buttonStyle(PressStyle()).task { await model.people.loadPortrait(p) }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func todayCard(_ c: Discover.Collection) -> some View {
        Button { model.open(c.source, title: c.title) } label: {
            CoverCard(title: "An diesem Tag", detail: "\(c.count.formatted()) Bilder aus früheren Jahren", symbol: "calendar.badge.clock", asset: c.cover, width: nil, height: 230)
        }
        .buttonStyle(PressStyle()).padding(.horizontal, 20)
    }

    private func row(_ title: String, _ list: [Discover.Collection]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 14) { ForEach(list) { CollectionButton(collection: $0) } }.padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }
}

struct CollectionButton: View {
    @Environment(AppModel.self) private var model
    let collection: Discover.Collection
    var width: CGFloat? = 168
    var body: some View {
        Button { model.open(collection.source, title: collection.title) } label: {
            CoverCard(title: collection.title.isEmpty ? "Ort wird bestimmt …" : collection.title, detail: "\(collection.count.formatted()) Bilder", symbol: collection.symbol, asset: collection.cover, width: width)
        }
        .buttonStyle(PressStyle())
    }
}

private struct SessionCard: View {
    let session: ShowSession
    @State private var cover: PHAsset?
    var body: some View {
        CoverCard(title: session.title, detail: "\(session.seen.count.formatted()) von \(session.total.formatted()) gesehen", symbol: "play.circle.fill", asset: cover, width: 250, height: 164, progress: session.fraction)
            .task(id: session.last) { cover = await PhotoLibrary.assets(ids: Array(session.last.prefix(1))).first }
    }
}

// MARK: Personen

struct PeopleView: View {
    @Environment(AppModel.self) private var model
    @State private var renaming: Person?
    @State private var newName = ""

    var body: some View {
        let store = model.people
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Tippe auf ein oder mehrere Gesichter. Halte eines gedrückt, um ihm einen Namen zu geben. Dann stehen die Namen auch in den Bildtexten.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if store.selection.count > 1 {
                        Picker("Auswahl", selection: Bindable(model).together) { Text("Alle Bilder von ihnen").tag(false); Text("Nur gemeinsame").tag(true) }.pickerStyle(.segmented)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 14)], spacing: 22) {
                        ForEach(store.persons) { person in
                            PersonBadge(person: person, isOn: store.selection.contains(person.id))
                                .onTapGesture { withAnimation(.bouncy) { if store.selection.contains(person.id) { store.selection.remove(person.id) } else { store.selection.insert(person.id) } } }
                                .contextMenu {
                                    Button("Name ändern", systemImage: "pencil") { newName = person.name ?? ""; renaming = person }
                                    Button("Sofort abspielen", systemImage: "play") { model.open(.people([person.id], together: false), title: person.name ?? "Ein Lieblingsmensch") }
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
            .safeAreaInset(edge: .bottom) { if !store.selectedPersons.isEmpty { startBar.transition(.move(edge: .bottom).combined(with: .opacity)) } }
            .animation(.smooth, value: store.selection.isEmpty)
        }
        .alert("Wer ist das?", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { person in
            TextField("Name", text: $newName)
            Button("Sichern") { store.rename(person.id, to: newName) }
            Button("Abbrechen", role: .cancel) {}
        }
    }

    @ViewBuilder private var empty: some View {
        if case .failed(let message) = model.index.state {
            ContentUnavailableView {
                Label("Die Gesichtsanalyse ist hier nicht möglich", systemImage: "person.crop.circle.badge.exclamationmark")
            } description: { Text("Unter Entdecken kannst du Bilder selbst wählen. In der Fotoauswahl von Apple lässt sich nach Personen suchen.\n\n\(message)") } actions: {
                Button("Erneut versuchen") { model.index.resumeIfNeeded() }.buttonStyle(.glass)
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
        .buttonStyle(.glassProminent).buttonBorderShape(.capsule).controlSize(.large)
        .disabled(model.isPreparing).padding(.horizontal, 20).padding(.bottom, 8)
    }
}

struct PersonBadge: View {
    @Environment(AppModel.self) private var model
    let person: Person
    let isOn: Bool
    var size: CGFloat = 96

    var body: some View {
        VStack(spacing: 9) {
            ZStack {
                Circle().fill(.white.opacity(0.08))
                if let image = model.people.portraits[person.id] { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) }
                else { Image(systemName: "person.fill").font(.largeTitle).foregroundStyle(.tertiary) }
            }
            .frame(width: size, height: size).clipShape(.circle)
            .overlay { Circle().strokeBorder(isOn ? Theme.gold : .white.opacity(0.18), lineWidth: isOn ? 4 : 1) }
            .overlay(alignment: .bottomTrailing) {
                if isOn { Image(systemName: "checkmark.circle.fill").font(.title2).symbolRenderingMode(.palette).foregroundStyle(.black, Theme.gold).transition(.scale) }
            }
            .shadow(color: isOn ? Theme.gold.opacity(0.45) : .clear, radius: 16)
            .scaleEffect(isOn ? 1.04 : 1)
            VStack(spacing: 2) {
                Text(person.name ?? "Unbenannt").font(.subheadline.weight(.medium)).foregroundStyle(person.name == nil ? .secondary : .primary).lineLimit(1)
                Text("\(person.count.formatted()) Bilder").font(.caption).foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: Entdecken

struct DiscoverView: View {
    @Environment(AppModel.self) private var model
    @State private var showPicker = false
    @State private var pickerItems: [PhotosPickerItem] = []
    private let columns = [GridItem(.adaptive(minimum: 155), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    GlassEffectContainer(spacing: 12) {
                        HStack(spacing: 12) {
                            NavigationLink { AlbumList() } label: { tile("Alben", "rectangle.stack.fill") }
                            Button { showPicker = true } label: { tile("Selbst wählen", "hand.tap.fill") }
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 20)
                    if !model.discover.places.isEmpty { places }
                    if !model.discover.topics.isEmpty { grid("Themen", model.discover.topics) } else if model.index.isWorking {
                        SectionTitle("Themen", "Entstehen von selbst, während deine Fotos entdeckt werden.")
                    }
                    if !model.discover.years.isEmpty { grid("Jahre", model.discover.years) }
                }
                .padding(.top, 8).padding(.bottom, 40)
            }
            .background { AmbientBackground() }
            .navigationTitle("Entdecken")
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
        Label(title, systemImage: symbol).font(.headline).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity).frame(height: 56).glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
    }

    private func grid(_ title: String, _ list: [Discover.Collection]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(title)
            LazyVGrid(columns: columns, spacing: 14) { ForEach(list) { CollectionButton(collection: $0, width: nil) } }.padding(.horizontal, 20)
        }
    }

    private var places: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Orte", "Tippe auf ein Bild auf der Karte.")
            Map(interactionModes: [.pan, .zoom]) {
                ForEach(model.discover.places) { p in
                    if let c = p.coordinate {
                        Annotation(p.title.components(separatedBy: ",")[0], coordinate: c) {
                            Button { model.open(p.source, title: p.title) } label: {
                                AssetImage(asset: p.cover, pixel: 200).frame(width: 52, height: 52).clipShape(.circle).overlay { Circle().strokeBorder(.white, lineWidth: 2.5) }.shadow(radius: 5)
                            }
                            .buttonStyle(PressStyle()).accessibilityLabel(p.title)
                        }
                    }
                }
            }
            .mapStyle(.imagery(elevation: .realistic))
            .frame(height: 340).clipShape(.rect(cornerRadius: 30, style: .continuous)).padding(.horizontal, 20)
            ScrollView(.horizontal) { LazyHStack(spacing: 14) { ForEach(model.discover.places) { CollectionButton(collection: $0) } }.padding(.horizontal, 20) }.scrollIndicators(.hidden)
        }
    }
}

struct AlbumList: View {
    @Environment(AppModel.self) private var model
    @State private var albums: [PhotoLibrary.Album]?

    var body: some View {
        List(albums ?? []) { album in
            Button { model.open(.album(album.id), title: album.title) } label: { LabeledContent(album.title, value: album.count.formatted()) }.foregroundStyle(.primary)
        }
        .overlay { if albums == nil { ProgressView() } }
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
                .buttonStyle(.glassProminent).controlSize(.large)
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
                    Text("Lass die App während der Show geöffnet. Mit dem Mond-Knopf wird das iPhone-Display dunkel, während der Fernseher weiterläuft. Ein USB-C-auf-HDMI-Kabel geht ebenfalls.")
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
