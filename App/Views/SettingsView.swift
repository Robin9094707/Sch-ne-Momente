import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var isSheet = false

    var body: some View {
        NavigationStack {
            Form {
                if !isSheet { Section { IndexStatus() } }
                Section {
                    link("Aussehen", "paintpalette.fill", .teal) { LookSettings() }
                    link("Fernseher", "tv.fill", .cyan) { TVSettings() }
                    link("Collagen", "rectangle.3.group", .orange) { CollageSettings() }
                    link("Übergänge und Effekte", "wand.and.sparkles", .purple) { EffectSettings() }
                    link("Infos und Orte", "mappin.and.ellipse", .green) { InfoSettings() }
                    link("Videos", "video.fill", .red) { VideoSettings() }
                    link("KI-Texte", "text.quote", .blue) { AISettings() }
                    link("Musik", "music.note", .pink) { MusicSettings() }
                }
                Section {
                    link("Nie zeigen", "eye.slash.fill", .gray) { HiddenPeopleView() }
                    link("Personen und Analyse", "person.2.fill", .indigo) { LibrarySettings() }
                }
                Section { LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") }
            }
            .scrollContentBackground(.hidden).background { AmbientBackground() }
            .navigationTitle("Einstellungen").navigationBarTitleDisplayMode(isSheet ? .inline : .large)
            .toolbar { if isSheet { Button("Fertig", systemImage: "checkmark") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }

    private func link<V: View>(_ title: String, _ symbol: String, _ color: Color, @ViewBuilder _ page: @escaping () -> V) -> some View {
        NavigationLink { page().navigationTitle(title).navigationBarTitleDisplayMode(.inline) } label: {
            Label { Text(title) } icon: { Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(.white).frame(width: 30, height: 30).background(color.gradient, in: .rect(cornerRadius: 8)) }
        }
    }
}

// MARK: Bausteine

private struct Choose<T: Titled>: View where T.AllCases: RandomAccessCollection {
    let title: String
    @Binding var value: T
    init(_ title: String, _ value: Binding<T>) { self.title = title; _value = value }
    var body: some View { Picker(title, selection: $value) { ForEach(T.allCases) { Text($0.title).tag($0) } } }
}

/// Mehrfachauswahl, bei der immer mindestens eines übrig bleibt.
private struct Several<T: Titled>: View where T.AllCases: RandomAccessCollection {
    @Binding var set: Set<T>
    var symbol: (T) -> String? = { _ in nil }
    var body: some View {
        ForEach(T.allCases) { x in
            Toggle(isOn: Binding(get: { set.contains(x) }, set: { on in if on { set.insert(x) } else if set.count > 1 { set.remove(x) } })) {
                if let s = symbol(x) { Label(x.title, systemImage: s) } else { Text(x.title) }
            }
        }
    }
}

struct IndexStatus: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let index = model.index
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if index.total > 0 { Text("\(Int(index.fraction * 100)) %").monospacedDigit().foregroundStyle(.secondary) }
            }
            if index.isWorking { ProgressView(value: index.fraction).tint(Theme.gold) }
            Text(detail).font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        if index.isWorking { Button(index.isPausedByUser ? "Fortsetzen" : "Anhalten", systemImage: index.isPausedByUser ? "play" : "pause") { index.isPausedByUser.toggle() } }
        if case .failed = index.state { Button("Erneut versuchen", systemImage: "arrow.clockwise") { index.resumeIfNeeded() } }
    }

    private var title: String {
        switch model.index.state {
        case .idle: "Wird vorbereitet"
        case .running: "Fotos werden entdeckt"
        case .paused: "Entdecken pausiert"
        case .done: "Alle Fotos entdeckt"
        case .failed: "Entdecken unterbrochen"
        }
    }

    private var detail: String {
        let i = model.index
        if case .failed(let m) = i.state { return m }
        var t = "\(i.done.formatted()) von \(i.total.formatted()) Fotos und Videos" + (i.remaining.map { " · \($0)" } ?? "")
        if i.waiting > 0 { t += "\n\(i.waiting.formatted()) waren gerade nicht aus iCloud ladbar und werden nachgeholt." }
        if i.isWorking { t += "\nJeder Schritt ist sofort gespeichert. Nach einem Neustart geht es genau hier weiter." }
        return t
    }
}

// MARK: Seiten

private struct LookSettings: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var show = model.show
        Form {
            Section("Farbwelt") {
                ForEach(ColorWorld.allCases) { w in
                    Button { withAnimation(.smooth) { show.settings.world = w } } label: {
                        HStack(spacing: 14) {
                            HStack(spacing: -8) { ForEach([w.night[1], w.night[2], w.accent], id: \.self) { Circle().fill($0).frame(width: 28, height: 28).overlay { Circle().strokeBorder(.white.opacity(0.3)) } } }
                            Text(w.title)
                            Spacer()
                            if show.settings.world == w { Image(systemName: "checkmark").foregroundStyle(Theme.gold) }
                        }
                    }
                    .foregroundStyle(.primary).accessibilityAddTraits(show.settings.world == w ? .isSelected : [])
                }
            }
            Section {
                Toggle("Tägliche Erinnerung", isOn: Binding(get: { show.settings.reminders }, set: { on in
                    Task { let ok = on ? await Reminders.allow() : false; show.settings.reminders = ok; await Reminders.schedule(ok) }
                }))
            } footer: { Text("Morgens um halb zehn, aber nur an Tagen, an denen es früher schon Bilder gab.") }
        }
    }
}

private struct TVSettings: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var show = model.show
        Form {
            Section {
                Choose("Schriftgröße", $show.settings.tvTextSize)
                VStack(alignment: .leading) {
                    LabeledContent("Rand", value: show.settings.tvMargin.formatted(.percent.precision(.fractionLength(0...1))))
                    Slider(value: $show.settings.tvMargin, in: 0...0.06, step: 0.005) { Text("Rand") }
                }
            } footer: { Text("Schneidet dein Fernseher etwas vom Bild ab, erhöhe den Rand.") }
            Section { Toggle("Weiterlaufen, wenn ich die App verlasse", isOn: $show.settings.keepPlaying) } footer: { Text("Während der Show entsteht nebenher ein Film mit Musik. Verlässt du die App, übernimmt er auf dem Fernseher. Kommst du zurück, geht die Show weiter. In jeder Sammlung kannst du das mit dem AirPlay-Knopf auch selbst starten.") }
            Section { Choose("Abendlicht", $show.settings.evening) } footer: { Text("Wärmere Farben und weniger Helligkeit, angenehm im dunklen Zimmer.") }
            Section("Mit dem iPhone in der Hand") {
                Label("Zieh die Vorschau mit zwei Fingern auf, dann wächst das Bild auch auf dem Fernseher.", systemImage: "arrow.up.left.and.arrow.down.right")
                Label("Schick Herzen und Konfetti auf den Fernseher.", systemImage: "heart.fill")
                Label("Klapp die Fernbedienung ein und stöbere weiter, die Show läuft.", systemImage: "chevron.down.circle.fill")
            }
        }
    }
}

private struct CollageSettings: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var show = model.show
        Form {
            Section {
                Picker("Bilder auf einmal", selection: $show.settings.photosPerCollage) { Text("Automatisch").tag(0); ForEach(1...12, id: \.self) { Text("\($0)").tag($0) } }
                VStack(alignment: .leading) {
                    LabeledContent("Anzeigedauer", value: "\(Int(show.settings.duration)) Sekunden")
                    Slider(value: $show.settings.duration, in: 5...60, step: 1) { Text("Anzeigedauer") }
                }
                Choose("Reihenfolge", $show.settings.order)
            }
            Section { Several(set: $show.settings.styles) { $0.symbol } } header: { Text("Stile") } footer: { Text("Mehrere Stile wechseln sich ab.") }
            Section {
                Toggle("Die schönsten Bilder bevorzugen", isOn: $show.settings.smartSelection)
                Toggle("Belege und Dokumente auslassen", isOn: $show.settings.skipDocuments)
                year("Ab Jahr", $show.settings.fromYear)
                year("Bis Jahr", $show.settings.toYear)
            } header: { Text("Auswahl") }
            Section("Besondere Folien") {
                Toggle("Zwischentitel bei neuem Jahr oder Ort", isOn: $show.settings.titles)
                Choose("Extras", $show.settings.specialFrequency)
                if show.settings.specialFrequency != .off { Several(set: $show.settings.specials) }
            }
            if !show.sessions.blocked.isEmpty {
                Section { Button("\(show.sessions.blocked.count) ausgeblendete Bilder wieder zeigen") { show.sessions.unblockAll() } }
            }
        }
    }

    private func year(_ title: String, _ value: Binding<Int>) -> some View {
        Picker(title, selection: value) {
            Text("Egal").tag(0)
            ForEach(model.discover.allYears, id: \.self) { Text(String($0)).tag($0) }
            if value.wrappedValue > 0, !model.discover.allYears.contains(value.wrappedValue) { Text(String(value.wrappedValue)).tag(value.wrappedValue) }
        }
    }
}

private struct EffectSettings: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var show = model.show
        Form {
            Section { Toggle("Stimmung führt Regie", isOn: $show.settings.moodDirects) } footer: {
                Text("Übergänge richten sich nach der Stimmung der Bilder. Ist die KI eingeschaltet, erkennt sie die Stimmung selbst.")
            }
            Section("Übergänge") { Several(set: $show.settings.transitions) }
            Section {
                Choose("Häufigkeit", $show.settings.effectFrequency)
                if show.settings.effectFrequency != .off { Several(set: $show.settings.effects) }
            } header: { Text("Fotoeffekte") } footer: { Text("Deine Originale bleiben unverändert.") }
            Section("Bewegung") {
                Choose("Licht, Staub und Filmkorn", $show.settings.atmosphere)
                Toggle("Tiefeneffekt", isOn: $show.settings.depth)
                VStack(alignment: .leading) {
                    LabeledContent("Sanfter Zoom", value: show.settings.zoom.formatted(.percent.precision(.fractionLength(0))))
                    Slider(value: $show.settings.zoom, in: 0...2, step: 0.25) { Text("Sanfter Zoom") }
                }
            }
        }
    }
}

private struct InfoSettings: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var show = model.show
        Form {
            Section {
                Choose("Bildinfos", $show.settings.info)
                Choose("Schriftgröße", $show.settings.textSize)
                Toggle("Kameradaten", isOn: $show.settings.showCamera)
                Toggle("Uhrzeit einblenden", isOn: $show.settings.showClock)
            }
            Section {
                Toggle("Ortsnamen", isOn: $show.settings.showPlaces)
                if show.settings.showPlaces {
                    Toggle("Kleine Karte im Bild", isOn: $show.settings.miniMap)
                    Choose("3D-Flug zu neuen Orten", $show.settings.mapFlights)
                }
            } header: { Text("Orte") } footer: { Text("Für Namen und Karten fragt iOS Apples Kartendienst mit den Koordinaten des Fotos.") }
        }
    }
}

private struct VideoSettings: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var show = model.show
        Form {
            Section {
                Choose("Filmmomente", $show.settings.videos)
                if show.settings.videos != .off {
                    VStack(alignment: .leading) {
                        LabeledContent("Höchstens", value: "\(Int(show.settings.clipLength)) Sekunden")
                        Slider(value: $show.settings.clipLength, in: 3...15, step: 1) { Text("Höchstlänge") }
                    }
                    Toggle("Mit Ton", isOn: $show.settings.clipSound)
                }
                Toggle("Live-Fotos bewegen", isOn: $show.settings.livePhotos)
                if show.settings.livePhotos { Choose("Einzeln und groß", $show.settings.liveAmount) }
            } footer: { Text("iOS sucht auf deinem Gerät die schönsten Stellen deiner Videos. Gezeigt werden nur diese kurzen Ausschnitte. Die Musik wird dabei leiser.") }
        }
    }
}

private struct AISettings: View {
    @Environment(AppModel.self) private var model
    @State private var importing = false

    var body: some View {
        @Bindable var show = model.show
        Form {
            Section {
                Choose("Texte schreiben mit", $show.settings.ai)
                if show.settings.ai == .apple { LabeledContent("Status", value: CaptionService.appleStatus) }
                if let error = show.captions.lastError { Text(error).font(.footnote).foregroundStyle(.secondary) }
            } footer: { Text("Beide Modelle laufen vollständig auf deinem Gerät. Die Show wartet nie auf die KI: Der Text erscheint, sobald er fertig ist.") }
            if show.settings.ai != .off {
                Section {
                    Choose("Anrede", $show.settings.voice)
                    Choose("Ton", $show.settings.captionTone)
                } footer: { Text("Namen vergibst du unter Personen. Formulierungen wie „2 Personen“ werden aussortiert.") }
            }
            if show.settings.ai == .gemma { Section("Google Gemma") { gemma } }
        }
    }

    @ViewBuilder private var gemma: some View {
        let store = model.show.captions.gemma
        if !GemmaStore.isSupported {
            Text("Gemma braucht ein Gerät mit mindestens 8 GB Arbeitsspeicher.").foregroundStyle(.secondary)
        } else {
            switch store.status {
            case .missing: download("Gemma 4 E2B laden (2,5 GB)")
            case .downloading(let p):
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: p) { Text("Gemma wird geladen: \(Int(p * 100)) %").monospacedDigit() }.tint(Theme.gold)
                    Text("Läuft im Hintergrund weiter. Du kannst die App verlassen, aber wische sie nicht aus der App-Übersicht.").font(.footnote).foregroundStyle(.secondary)
                }
                Button("Anhalten", systemImage: "pause") { store.pauseDownload() }
                Button("Abbrechen", role: .destructive) { store.cancelDownload() }
            case .paused:
                Button("Download fortsetzen", systemImage: "play") { store.startDownload() }
                Button("Verwerfen", role: .destructive) { store.cancelDownload() }
            case .checking: HStack(spacing: 10) { ProgressView(); Text("Datei wird geprüft …") }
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
        Button("Eigenes Gemma-Modell wählen (.litertlm)", systemImage: "folder") { importing = true }
            .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "litertlm") ?? .data, .data]) {
                if case .success(let url) = $0 { Task { await model.show.captions.gemma.importModel(url) } }
            }
    }
}

private struct MusicSettings: View {
    @Environment(AppModel.self) private var model
    @State private var importing = false
    var body: some View {
        @Bindable var show = model.show
        Form {
            Section {
                Choose("Musik", $show.settings.music)
                if show.settings.music == .single { Picker("Stück", selection: $show.settings.track) { ForEach(Track.allCases) { Text($0.title).tag($0) } } }
                if show.settings.music != .off, show.settings.music != .external {
                    Slider(value: $show.settings.volume, in: 0.05...1) { Text("Lautstärke") } minimumValueLabel: { Image(systemName: "speaker.fill") } maximumValueLabel: { Image(systemName: "speaker.wave.3.fill") }
                }
                Toggle("Bilder wechseln im Takt", isOn: $show.settings.onBeat)
            } footer: { Text("Die 18 mitgelieferten Stücke wurden eigens für diese App erzeugt und sind frei von fremden Rechten.") }
            if show.settings.music == .own {
                Section("Eigene Dateien") {
                    ForEach(show.music.ownFiles, id: \.self) { Text($0.deletingPathExtension().lastPathComponent) }.onDelete { $0.map { show.music.ownFiles[$0] }.forEach(show.music.removeOwn) }
                    Button("Musikdateien hinzufügen", systemImage: "plus") { importing = true }
                        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio], allowsMultipleSelection: true) { if case .success(let urls) = $0 { show.music.importFiles(urls) } }
                }
            }
        }
    }
}

private struct LibrarySettings: View {
    @Environment(AppModel.self) private var model
    @State private var asksReset = false
    var body: some View {
        @Bindable var show = model.show
        Form {
            Section { IndexStatus() }
            Section {
                Toggle("Im Hintergrund weiterarbeiten", isOn: $show.settings.backgroundWork)
                Toggle("Auch während der Show", isOn: $show.settings.indexDuringShow)
            } footer: { Text("iOS zeigt dafür einen eigenen Fortschrittsbalken und entscheidet, wie lange die App arbeiten darf. Nachts beim Laden geht es von selbst weiter.") }
            Section {
                Choose("Personen aus", $show.settings.peopleSource).onChange(of: show.settings.peopleSource) { model.changePeopleSource() }
                LabeledContent("Zurzeit genutzt", value: model.people.usesApplePeople ? "Apple Fotos" : "Eigene Analyse")
            } footer: { Text("Der Zugriff auf die Personen aus Apple Fotos nutzt eine nicht dokumentierte Schnittstelle. Gibt iOS sie nicht frei, erkennt die App Gesichter selbst.") }
            Section { Button("Alles neu analysieren", role: .destructive) { asksReset = true } }
                .confirmationDialog("Der bisherige Stand der Analyse wird gelöscht. Deine Fotos und Namen bleiben erhalten.", isPresented: $asksReset, titleVisibility: .visible) { Button("Neu analysieren", role: .destructive) { model.reindex() } }
        }
    }
}
