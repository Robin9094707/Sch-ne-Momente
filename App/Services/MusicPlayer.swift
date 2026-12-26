import AVFoundation

enum Track: String, Codable, CaseIterable, Identifiable {
    case morgenlicht, goldenestunde, sommertag, fernweh, abendruhe, erinnerung
    var id: String { rawValue }
    var title: String {
        switch self {
        case .morgenlicht: "Morgenlicht"
        case .goldenestunde: "Goldene Stunde"
        case .sommertag: "Sommertag"
        case .fernweh: "Fernweh"
        case .abendruhe: "Abendruhe"
        case .erinnerung: "Erinnerung"
        }
    }
    var url: URL? { Bundle.main.url(forResource: rawValue, withExtension: "m4a") }

    /// Musik passend zu Licht, Farbe, Jahres- und Uhrzeit der Bilder.
    static func matching(_ tone: Tone, date: Date?) -> [Track] {
        let c = Calendar.current
        let hour = date.map { c.component(.hour, from: $0) } ?? 14, month = date.map { c.component(.month, from: $0) } ?? 6
        let years = date.map { c.dateComponents([.year], from: $0, to: .now).year ?? 0 } ?? 0
        if tone.brightness < 0.25 || hour >= 21 || hour < 5 { return [.abendruhe, .erinnerung] }
        if hour < 10 { return [.morgenlicht, .fernweh] }
        if tone.warmth > 0.12 || hour >= 18 { return [.goldenestunde, .erinnerung] }
        if (5...9).contains(month), tone.brightness > 0.4 { return [.sommertag, .fernweh] }
        return years > 5 ? [.erinnerung, .morgenlicht] : [.fernweh, .goldenestunde]
    }
}

/// Spielt endlos Musik und blendet weich zwischen den Stücken über.
@MainActor @Observable final class MusicPlayer {
    private(set) var title: String?
    private(set) var ownFiles: [URL] = []
    private var player: AVAudioPlayer?
    private var fading: [AVAudioPlayer] = []
    private var settings = ShowSettings()
    private var active = false
    private var paused = false
    private var started = Date.now
    private var wanted: [Track] = [.goldenestunde, .fernweh]
    private var recent: [String] = []
    private var watcher: Task<Void, Never>?
    private static let folder = URL.documentsDirectory.appending(path: "Musik", directoryHint: .isDirectory)

    init() { refreshOwn() }

    private func refreshOwn() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let types: Set = ["mp3", "m4a", "aac", "wav", "aif", "aiff", "flac", "caf"]
        ownFiles = ((try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { types.contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func importFiles(_ urls: [URL]) {
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let target = Self.folder.appending(path: url.lastPathComponent)
            if !FileManager.default.fileExists(atPath: target.path(percentEncoded: false)) { try? FileManager.default.copyItem(at: url, to: target) }
        }
        refreshOwn()
    }

    func removeOwn(_ url: URL) { try? FileManager.default.removeItem(at: url); refreshOwn() }

    func start(_ s: ShowSettings) {
        settings = s; active = true; paused = false; recent = []
        configureSession()
        watcher = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard active, !paused, let p = player else { continue }
                if p.duration - p.currentTime < 6 || !p.isPlaying { playNext() }
            }
        }
        // Kurz auf die Stimmung des ersten Bildes warten.
        if s.music != .auto { playNext() }
    }

    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        let mixes = settings.music == .external || settings.music == .off
        try? session.setCategory(.playback, options: mixes ? [.mixWithOthers] : [])
        try? session.setActive(true)
    }

    func stop() {
        guard active else { return }
        active = false; watcher?.cancel(); title = nil
        let old = player; player = nil
        old?.setVolume(0, fadeDuration: 1.5)
        Task { try? await Task.sleep(for: .seconds(1.6)); old?.stop(); if !active { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) } }
    }

    func setPaused(_ p: Bool) { paused = p; if p { player?.pause(); fading.forEach { $0.stop() } } else { player?.play() } }

    func apply(_ s: ShowSettings) {
        let old = settings
        settings = s
        guard active else { return }
        if old.volume != s.volume { player?.volume = Float(s.volume) }
        if old.music != s.music || (s.music == .single && old.track != s.track) { configureSession(); playNext() }
    }

    func follow(tone: Tone, date: Date?) {
        wanted = Track.matching(tone, date: date)
        guard active, !paused, settings.music == .auto else { return }
        // Stimmungswechsel frühestens nach anderthalb Minuten, damit die Musik nicht springt.
        let fits = title.map { t in wanted.contains { $0.title == t } } ?? false
        if player == nil || (!fits && Date.now.timeIntervalSince(started) > 90) { playNext() }
    }

    private func playNext() {
        let choice: (URL, String)? = switch settings.music {
        case .off, .external: nil
        case .single: settings.track.url.map { ($0, settings.track.title) }
        case .own: pick(ownFiles.map { ($0, $0.deletingPathExtension().lastPathComponent) })
        case .auto: pick(wanted.compactMap { t in t.url.map { ($0, t.title) } })
        }
        fadeOut()
        guard let (url, name) = choice, let p = try? AVAudioPlayer(contentsOf: url) else { title = nil; return }
        p.volume = 0
        p.play()
        p.setVolume(Float(settings.volume), fadeDuration: 4)
        player = p; title = name; started = .now
        recent.append(name)
    }

    private func pick(_ list: [(URL, String)]) -> (URL, String)? {
        // Das am längsten nicht gespielte Stück zuerst.
        list.min { (recent.lastIndex(of: $0.1) ?? -1) < (recent.lastIndex(of: $1.1) ?? -1) }
    }

    private func fadeOut() {
        guard let old = player else { return }
        player = nil
        fading.append(old)
        old.setVolume(0, fadeDuration: 5)
        Task { try? await Task.sleep(for: .seconds(5.2)); old.stop(); fading.removeAll { $0 === old } }
    }
}
