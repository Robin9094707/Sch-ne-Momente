import Photos
import PhotosUI
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var showSettings = false
    @State private var showAirPlay = false
    @State private var showAlbums = false
    @State private var showPicker = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var renaming: Person?
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackground()
                switch model.access {
                case .authorized, .limited: content
                default: WelcomeView()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showAirPlay = true } label: { Image(systemName: model.tv == nil ? "airplay.video" : "tv.badge.checkmark") }
                        .accessibilityLabel("Fernseher verbinden")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("Einstellungen")
                }
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showAirPlay) { AirPlayView().presentationDetents([.medium, .large]) }
        .sheet(isPresented: $showAlbums) { AlbumPicker() }
        .photosPicker(isPresented: $showPicker, selection: $pickerItems, maxSelectionCount: nil, matching: .images, photoLibrary: .shared())
        .onChange(of: pickerItems) {
            model.picked = pickerItems.compactMap(\.itemIdentifier)
            if !model.picked.isEmpty { model.source = .picked }
        }
        .alert("Wer ist das?", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { person in
            TextField("Name", text: $newName)
            Button("Sichern") { model.people.rename(person.id, to: newName) }
            Button("Abbrechen", role: .cancel) {}
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Schöne Momente").font(.system(size: 40, weight: .semibold, design: .serif))
                    Text("Wen möchtest du heute sehen?").font(.title3).foregroundStyle(.secondary)
                }
                if model.access == .limited { limitedHint }
                sources
                if model.source == .people { people }
            }
            .padding(.horizontal, 20).padding(.bottom, 140)
        }
        .safeAreaInset(edge: .bottom) { startBar }
    }

    private var limitedHint: some View {
        Label("Die App sieht nur einzelne freigegebene Fotos. Erlaube in den iOS-Einstellungen den Zugriff auf alle Fotos.", systemImage: "exclamationmark.triangle")
            .font(.footnote).padding(16).glassEffect(.regular, in: .rect(cornerRadius: 20))
    }

    private var sources: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    chip("Personen", "person.2.fill", model.source == .people) { model.source = .people }
                    chip("Alle Fotos", "photo.on.rectangle.angled", model.source == .all) { model.source = .all }
                    chip("Favoriten", "heart.fill", model.source == .favorites) { model.source = .favorites }
                    chip(isAlbum ? model.albumTitle ?? "Album" : "Album", "rectangle.stack.fill", isAlbum) { showAlbums = true }
                    chip(model.picked.isEmpty ? "Selbst wählen" : "\(model.picked.count) gewählt", "hand.tap.fill", model.source == .picked) { showPicker = true }
                }
            }
        }
        .scrollIndicators(.hidden).scrollClipDisabled()
    }

    private var isAlbum: Bool { if case .album = model.source { true } else { false } }

    private func chip(_ title: String, _ symbol: String, _ on: Bool, action: @escaping () -> Void) -> some View {
        Button { withAnimation(.smooth) { action() } } label: {
            Label(title, systemImage: symbol).font(.subheadline.weight(.medium)).padding(.horizontal, 16).padding(.vertical, 11)
                .foregroundStyle(on ? AnyShapeStyle(.black) : AnyShapeStyle(.white))
        }
        .buttonStyle(.plain)
        .glassEffect(on ? .regular.tint(Theme.gold).interactive() : .regular.interactive())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private var people: some View {
        let store = model.people
        if store.selection.count > 1 {
            Picker("Auswahl", selection: Bindable(model).together) {
                Text("Alle Fotos von ihnen").tag(false)
                Text("Nur gemeinsame").tag(true)
            }
            .pickerStyle(.segmented)
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 14)], spacing: 22) {
            ForEach(store.persons) { person in
                PersonBadge(person: person, isOn: store.selection.contains(person.id))
                    .onTapGesture {
                        withAnimation(.bouncy) {
                            if store.selection.contains(person.id) { store.selection.remove(person.id) } else { store.selection.insert(person.id) }
                        }
                    }
                    .contextMenu { Button("Name ändern", systemImage: "pencil") { newName = person.name ?? ""; renaming = person } }
                    .task { await store.loadPortrait(person) }
            }
        }
        .sensoryFeedback(.selection, trigger: store.selection)
        status
    }

    @ViewBuilder private var status: some View {
        let store = model.people
        switch store.phase {
        case .scanning:
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(store.persons.isEmpty ? "Gesichter werden gesucht …" : "Es kommen laufend Personen dazu")
                    Spacer()
                    Text("\(store.done.formatted()) / \(store.total.formatted())").monospacedDigit().foregroundStyle(.secondary)
                }
                ProgressView(value: Double(store.done), total: Double(max(store.total, 1)))
                Text("Du kannst jederzeit schon starten. Tippe lange auf ein Gesicht, um ihm einen Namen zu geben.").font(.footnote).foregroundStyle(.secondary)
            }
            .font(.subheadline).padding(18).glassEffect(.regular, in: .rect(cornerRadius: 24))
        case .loading, .idle:
            ProgressView().frame(maxWidth: .infinity).padding(40)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 10) {
                Label("Die Gesichtsanalyse ist hier nicht möglich", systemImage: "person.crop.circle.badge.exclamationmark").font(.headline)
                Text("Tippe auf „Selbst wählen“: In der Fotoauswahl von Apple kannst du nach Personen suchen und deren Bilder übernehmen.").font(.subheadline).foregroundStyle(.secondary)
                Text(message).font(.caption2).foregroundStyle(.tertiary)
                Button("Erneut versuchen") { store.start(source: model.show.settings.peopleSource) }.buttonStyle(.glass)
            }
            .padding(18).glassEffect(.regular, in: .rect(cornerRadius: 24))
        case .ready:
            if store.persons.isEmpty {
                Text("Es wurden noch keine Personen gefunden, die auf mindestens drei Fotos zu sehen sind.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var startBar: some View {
        Button { Task { await model.play() } } label: {
            HStack(spacing: 12) {
                if model.isPreparing { ProgressView().tint(.black) } else { Image(systemName: model.tv == nil ? "play.fill" : "play.tv.fill") }
                Text(startTitle).lineLimit(1).minimumScaleFactor(0.7)
            }
            .font(.title3.weight(.semibold)).foregroundStyle(.black).frame(maxWidth: 460).frame(height: 38).frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent).buttonBorderShape(.capsule).controlSize(.large)
        .disabled(!model.canStart || model.isPreparing)
        .padding(.horizontal, 20).padding(.bottom, 8)
    }

    private var startTitle: String {
        guard model.source == .people else { return model.tv == nil ? "Momente genießen" : "Auf dem Fernseher starten" }
        let chosen = model.people.selectedPersons
        if chosen.isEmpty { return "Wähle ein Gesicht" }
        let names = chosen.compactMap(\.name)
        if names.count == chosen.count, names.count <= 3 { return "Momente mit " + names.formatted(.list(type: .and).locale(Locale(identifier: "de_DE"))) }
        return chosen.count == 1 ? "Momente genießen" : "Momente mit \(chosen.count) Personen"
    }
}

struct PersonBadge: View {
    @Environment(AppModel.self) private var model
    let person: Person
    let isOn: Bool

    var body: some View {
        VStack(spacing: 9) {
            ZStack {
                Circle().fill(.white.opacity(0.08))
                if let image = model.people.portraits[person.id] {
                    Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
                } else {
                    Image(systemName: "person.fill").font(.largeTitle).foregroundStyle(.tertiary)
                }
            }
            .frame(width: 96, height: 96).clipShape(.circle)
            .overlay { Circle().strokeBorder(isOn ? Theme.gold : .white.opacity(0.18), lineWidth: isOn ? 4 : 1) }
            .overlay(alignment: .bottomTrailing) {
                if isOn { Image(systemName: "checkmark.circle.fill").font(.title2).symbolRenderingMode(.palette).foregroundStyle(.black, Theme.gold).transition(.scale) }
            }
            .shadow(color: isOn ? Theme.gold.opacity(0.45) : .clear, radius: 16)
            .scaleEffect(isOn ? 1.04 : 1)
            VStack(spacing: 2) {
                Text(person.name ?? "Unbenannt").font(.subheadline.weight(.medium)).foregroundStyle(person.name == nil ? .secondary : .primary).lineLimit(1)
                Text("\(person.count.formatted()) Fotos").font(.caption).foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            Image(systemName: "photo.stack.fill").font(.system(size: 70, weight: .light)).foregroundStyle(Theme.gold)
            Text("Schöne Momente").font(.system(size: 42, weight: .semibold, design: .serif))
            Text("Wähle ein paar Gesichter und genieße stundenlang Collagen aus deiner ganzen Mediathek – auf dem iPhone oder groß auf dem Fernseher.")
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
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            model.access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            model.begin()
        }
    }
}

struct AlbumPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var albums: [PhotoLibrary.Album]?

    var body: some View {
        NavigationStack {
            List(albums ?? []) { album in
                Button { model.albumTitle = album.title; model.source = .album(album.id); dismiss() } label: {
                    LabeledContent(album.title, value: album.count.formatted())
                }
                .foregroundStyle(.primary)
            }
            .overlay { if albums == nil { ProgressView() } }
            .navigationTitle("Album").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Schließen", systemImage: "xmark") { dismiss() } }
        }
        .task { albums = await PhotoLibrary.albums() }
    }
}

struct AirPlayView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Label(model.tv == nil ? "Fernseher verbinden" : "Fernseher verbunden", systemImage: model.tv == nil ? "airplay.video" : "checkmark.circle.fill")
                    .font(.title2.weight(.semibold))
                if let tv = model.tv {
                    Text("\(Int(tv.width)) × \(Int(tv.height)) Bildpunkte. Die Collagen füllen den ganzen Fernseher, dein iPhone wird zur Fernbedienung.").foregroundStyle(.secondary)
                } else {
                    step(1, "Öffne das Kontrollzentrum: vom rechten oberen Rand nach unten wischen.")
                    step(2, "Tippe auf „Bildschirmsynchronisierung“ und wähle Apple TV oder deinen AirPlay-Fernseher.")
                    step(3, "Kehre hierher zurück. Der Fernseher zeigt die Collagen randlos im Querformat, nicht dein iPhone-Display.")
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
