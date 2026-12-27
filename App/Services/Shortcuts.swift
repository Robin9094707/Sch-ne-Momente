import AppIntents

struct PlayMomentsIntent: AppIntent {
    static let title: LocalizedStringResource = "Schöne Momente abspielen"
    static let description = IntentDescription("Startet eine Show aus deinen Fotos, auf Wunsch passend zu einer Suche.")
    static let openAppWhenRun = true
    @Parameter(title: "Suche", description: "Zum Beispiel: Strand Sommer 2021") var query: String?

    @MainActor func perform() async throws -> some IntentResult {
        let model = AppModel.shared, text = query?.trimmingCharacters(in: .whitespaces) ?? ""
        await model.begin()
        if text.isEmpty { await model.play(.all, title: "Alle Momente") } else { await model.play(.search(text), title: text) }
        return .result()
    }
}

struct ShortcutList: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PlayMomentsIntent(), phrases: ["Starte \(.applicationName)", "Zeig mir \(.applicationName)", "Spiele \(.applicationName) ab"], shortTitle: "Show starten", systemImageName: "play.fill")
    }
}
