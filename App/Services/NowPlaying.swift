import MediaPlayer
import UIKit

/// Steuerung über Sperrbildschirm, Kontrollzentrum, AirPods und Apple Watch.
@MainActor final class NowPlaying {
    static let shared = NowPlaying()
    private var isReady = false

    func connect(_ show: ShowEngine, away: AwayPlayer) {
        guard !isReady else { return }
        isReady = true
        let c = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor () -> Void) {
            command.addTarget { _ in Task { @MainActor in if away.state != .playing, show.isActive { action() } }; return .success }
        }
        for command in [c.togglePlayPauseCommand, c.pauseCommand, c.playCommand] {
            command.addTarget { _ in Task { @MainActor in if away.state == .playing, command === c.togglePlayPauseCommand || (command === c.pauseCommand) != away.isPaused { away.toggle() } }; return .success }
        }
        on(c.nextTrackCommand) { show.next() }
        on(c.previousTrackCommand) { show.previous() }
        on(c.togglePlayPauseCommand) { show.togglePause() }
        on(c.pauseCommand) { if !show.isPaused { show.togglePause() } }
        on(c.playCommand) { if show.isPaused { show.togglePause() } }
    }

    func update(title: String, show: String, image: UIImage?) {
        var info: [String: Any] = [MPMediaItemPropertyTitle: title, MPMediaItemPropertyArtist: show, MPNowPlayingInfoPropertyIsLiveStream: true]
        if let small = image?.preparingThumbnail(of: CaptionService.fit(image!.size, 500)) { info[MPMediaItemPropertyArtwork] = Self.artwork(small) }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// Das System fragt das Bild auf einem eigenen Thread ab.
    nonisolated private static func artwork(_ image: UIImage) -> MPMediaItemArtwork { MPMediaItemArtwork(boundsSize: image.size) { _ in image } }

    func clear() { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil }
}
