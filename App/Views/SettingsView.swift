import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var importingMusic = false
    @State private var importingModel = false

    var body: some View {
        @Bindable var show = model.show
        NavigationStack {
            Form {
                Section("Collagen") {
                    Picker("Bilder auf einmal", selection: $show.settings.photosPerCollage) {
                        Text("Automatisch").tag(0)
                        ForEach(1...12, id: \.self) { Text("\($0)").tag($0) }
                    }
                    VStack(alignment: .leading) {
                        LabeledContent("Anzeigedauer", value: "\(Int(show.settings.duration)) Sekunden")
                        Slider(value: $show.settings.duration, in: 5...60, step: 1) { Text("Anzeigedauer") }
                    }
                    Picker("Reihenfolge", selection: $show.settings.order) { ForEach(ShowOrder.allCases) { Text($0.title).tag($0) } }
                }
                Section {
                    ForEach(CollageStyle.allCases) { style in
                        Toggle(isOn: Binding(get: { show.settings.styles.contains(style) }, set: { on in
                            if on { show.settings.styles.insert(style) } else if show.settings.styles.count > 1 { show.settings.styles.remove(style) }
                        })) { Label(style.title, systemImage: style.symbol) }
                    }
                } header: { Text("Stile") } footer: { Text("Mehrere Stile wechseln sich ab.") }
                Section {
                    Picker("Bildinfos", selection: $show.settings.info) { ForEach(InfoMode.allCases) { Text($0.title).tag($0) } }
                    Toggle("Orte", isOn: $show.settings.showPlaces)
                    Toggle("Kameradaten", isOn: $show.settings.showCamera)
                } header: { Text("Infos im Bild") } footer: {
                    Text("Für Ortsnamen fragt iOS Apples Kartendienst mit den Koordinaten des Fotos. Kameradaten erscheinen, wenn das Original auf dem Gerät liegt.")
                }
                Section {
                    Picker("Texte schreiben mit", selection: $show.settings.ai) { ForEach(AIProvider.allCases) { Text($0.title).tag($0) } }
                    if show.settings.ai == .apple { LabeledContent("Status", value: CaptionService.appleStatus) }
                    if show.settings.ai == .gemma { gemma }
                    if let error = show.captions.lastError { Text(error).font(.footnote).foregroundStyle(.secondary) }
                } header: { Text("KI-Texte") } footer: { Text("Beide Modelle laufen vollständig auf deinem Gerät. Die Show wartet nie auf die KI: Der Text erscheint, sobald er fertig ist.") }
                Section {
                    Picker("Musik", selection: $show.settings.music) { ForEach(MusicMode.allCases) { Text($0.title).tag($0) } }
                    if show.settings.music == .single { Picker("Stück", selection: $show.settings.track) { ForEach(Track.allCases) { Text($0.title).tag($0) } } }
                    if show.settings.music == .own {
                        ForEach(show.music.ownFiles, id: \.self) { Text($0.deletingPathExtension().lastPathComponent) }
                            .onDelete { $0.map { show.music.ownFiles[$0] }.forEach(show.music.removeOwn) }
                        Button("Musikdateien hinzufügen", systemImage: "plus") { importingMusic = true }
                            .fileImporter(isPresented: $importingMusic, allowedContentTypes: [.audio], allowsMultipleSelection: true) { if case .success(let urls) = $0 { show.music.importFiles(urls) } }
                    }
                    if show.settings.music != .off, show.settings.music != .external {
                        Slider(value: $show.settings.volume, in: 0.05...1) { Text("Lautstärke") } minimumValueLabel: { Image(systemName: "speaker.fill") } maximumValueLabel: { Image(systemName: "speaker.wave.3.fill") }
                    }
                } header: { Text("Musik") } footer: { Text("Die sechs mitgelieferten Stücke wurden eigens für diese App erzeugt und sind frei von fremden Rechten.") }
                Section {
                    Picker("Personen aus", selection: $show.settings.peopleSource) { ForEach(PeopleSource.allCases) { Text($0.title).tag($0) } }
                        .onChange(of: show.settings.peopleSource) { _, new in model.people.start(source: new) }
                    LabeledContent("Zurzeit genutzt", value: model.people.usesApplePeople ? "Apple Fotos" : "Eigene Analyse")
                    if !model.people.usesApplePeople { Button("Gesichter neu analysieren") { model.people.rescan() } }
                } header: { Text("Personen") } footer: {
                    Text("Der Zugriff auf die Personen aus Apple Fotos nutzt eine nicht dokumentierte Schnittstelle. Gibt iOS sie nicht frei, erkennt die App Gesichter selbst.")
                }
            }
            .navigationTitle("Einstellungen").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fertig", systemImage: "checkmark") { dismiss() } }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var gemma: some View {
        let store = model.show.captions.gemma
        if !GemmaStore.isSupported {
            Text("Gemma braucht ein Gerät mit mindestens 8 GB Arbeitsspeicher.").foregroundStyle(.secondary)
        } else {
            switch store.status {
            case .missing: download("Gemma 4 E2B laden (2,5 GB)")
            case .downloading(let p):
                VStack(alignment: .leading) {
                    ProgressView(value: p) { Text("Gemma wird geladen: \(Int(p * 100)) %").monospacedDigit() }
                    Text("Bitte die App dabei geöffnet lassen.").font(.footnote).foregroundStyle(.secondary)
                }
                Button("Abbrechen", role: .cancel) { store.cancelDownload() }
            case .checking: HStack { ProgressView(); Text("Datei wird geprüft …") }
            case .ready:
                LabeledContent("Modell", value: store.modelName ?? "Gemma")
                Button("Modell löschen", role: .destructive) { Task { await store.delete() } }
            case .failed(let message):
                Text(message).foregroundStyle(.secondary)
                download("Erneut laden")
            }
        }
    }

    @ViewBuilder private func download(_ title: String) -> some View {
        Button(title, systemImage: "arrow.down.circle") { model.show.captions.gemma.startDownload() }
        Button("Eigenes Gemma-Modell wählen (.litertlm)", systemImage: "folder") { importingModel = true }
            .fileImporter(isPresented: $importingModel, allowedContentTypes: [UTType(filenameExtension: "litertlm") ?? .data, .data]) {
                if case .success(let url) = $0 { Task { await model.show.captions.gemma.importModel(url) } }
            }
    }
}
