import AVFoundation
import AVKit
import Photos
import SwiftUI

/// Lässt die Show weiterlaufen, wenn man die App verlässt. iOS hält die Bühne einer App im Hintergrund an,
/// ein fertiger Film darf per AirPlay aber weiterspielen. Deshalb entsteht hier einer auf Vorrat.
@MainActor @Observable final class AwayPlayer {
    enum State: Equatable { case idle, preparing(Double), ready, playing, failed(String) }
    private(set) var state = State.idle
    private(set) var title = ""
    private(set) var isOnTV = false
    private(set) var isPaused = false
    let player = AVPlayer()
    private var film: URL?
    private var task: Task<Void, Never>?
    private var tokens: [Any] = []
    private var used: [PHAsset] = []
    /// Die Regel, wer und was gezeigt werden darf. Sie gilt auch für schon fertige Filme.
    @ObservationIgnored var isAllowed: (PHAsset) -> Bool = { _ in true }

    init() {
        // Filme früherer Starts aufräumen.
        let temp = FileManager.default.temporaryDirectory
        for f in (try? FileManager.default.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil)) ?? [] where f.lastPathComponent.hasPrefix("weiter-") { try? FileManager.default.removeItem(at: f) }
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        player.preventsDisplaySleepDuringVideoPlayback = true
        tokens = [player.observe(\.isExternalPlaybackActive) { [weak self] p, _ in let on = p.isExternalPlaybackActive; Task { @MainActor in self?.isOnTV = on } }]
    }

    var isReady: Bool { film != nil }
    var isPreparing: Bool { if case .preparing = state { true } else { false } }

    /// - Parameter gentle: Läuft nebenher eine Show, lässt die Arbeit ihr den Vortritt.
    func prepare(_ assets: [PHAsset], title: String, insights: [String: Insight], minutes: Int, volume: Double, gentle: Bool) {
        discard()
        self.title = title
        let chosen = FilmMaker.pick(assets.filter(isAllowed), insights: insights, count: FilmMaker.need(minutes))
        used = chosen
        state = .preparing(0)
        task = Task(priority: gentle ? .utility : .userInitiated) {
            do {
                let url = try await FilmMaker.long(title: title, assets: chosen, insights: insights, minutes: minutes, volume: volume, gentle: gentle) { p in Task { @MainActor [weak self] in if self?.isPreparing == true { self?.state = .preparing(p) } } }
                try Task.checkCancellation()
                film = url; state = .ready
            } catch is CancellationError {} catch { state = .failed(error.localizedDescription) }
        }
    }

    /// Verwirft den Film, sobald ein Bild darin nicht mehr gezeigt werden darf.
    func check() { if !used.allSatisfy(isAllowed) { discard() } }

    func play() {
        check()
        guard let film else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        let item = AVPlayerItem(url: film)
        tokens = Array(tokens.prefix(1)) + [NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak player] _ in player?.seek(to: .zero); player?.play() }]
        player.replaceCurrentItem(with: item)
        player.play()
        state = .playing; isPaused = false
        NowPlaying.shared.update(title: title, show: "Schöne Momente", image: nil)
    }

    func toggle() { guard state == .playing else { return }; if isPaused { player.play() } else { player.pause() }; isPaused.toggle() }

    func stop() { guard state == .playing else { return }; player.pause(); player.replaceCurrentItem(with: nil); state = film == nil ? .idle : .ready }

    /// Etwa wenn jemand ausgeblendet wurde: Der alte Film darf dann nicht mehr laufen.
    func discard() {
        task?.cancel(); task = nil
        if state == .playing { player.pause(); player.replaceCurrentItem(with: nil) }
        if let film { try? FileManager.default.removeItem(at: film) }
        film = nil; used = []; state = .idle
    }

    /// Im Hintergrund darf iOS nicht weiterrechnen lassen.
    func interrupt() { if isPreparing { discard() } }
}

/// Der AirPlay-Knopf von iOS.
struct RouteButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView(); v.prioritizesVideoDevices = true; v.tintColor = .white; v.activeTintColor = UIColor(Theme.gold); return v
    }
    func updateUIView(_ v: AVRoutePickerView, context: Context) {}
}
