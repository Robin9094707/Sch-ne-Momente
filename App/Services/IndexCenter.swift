import Photos
import SwiftUI

/// Steuert die Indexierung und kennt alles, was über die Mediathek bekannt ist.
@MainActor @Observable final class IndexCenter {
    enum State: Equatable { case idle, running, paused, done, failed(String) }

    private(set) var state = State.idle
    private(set) var done = 0
    private(set) var total = 0
    private(set) var waiting = 0
    private(set) var remaining: String?
    private(set) var isLoaded = false
    /// Zählt hoch, wenn neue Erkenntnisse da sind (für Themen und Titelbilder).
    private(set) var revision = 0
    @ObservationIgnored private(set) var insights: [String: Insight] = [:]
    @ObservationIgnored private(set) var clips: [String: [VideoClip]] = [:]
    @ObservationIgnored var onClusters: (([Indexer.Cluster]) async -> Void)?
    @ObservationIgnored var settings: () -> ShowSettings = { ShowSettings() }
    @ObservationIgnored var isShowing: () -> Bool = { false }
    var isPausedByUser = UserDefaults.standard.bool(forKey: "indexPause") {
        didSet { UserDefaults.standard.set(isPausedByUser, forKey: "indexPause"); state = isPausedByUser ? .paused : .running }
    }

    private let indexer = Indexer()
    private var task: Task<Void, Never>?
    private var pace = Pace()
    private var needsFaces = false

    var fraction: Double { total > 0 ? Double(done) / Double(total) : 0 }
    var isWorking: Bool { state == .running || state == .paused }

    func load() async -> [Indexer.Cluster] {
        let saved = await Indexer.saved()
        insights = Dictionary(saved.insights.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        clips = Dictionary(saved.videos.map { ($0.id, $0.clips) }, uniquingKeysWith: { $1 })
        isLoaded = true
        revision += 1
        return saved.clusters
    }

    func start(needsFaces: Bool) {
        self.needsFaces = needsFaces
        let previous = task
        previous?.cancel()
        task = Task { await previous?.value; await run() }
    }

    /// Nach dem Zurückkehren in die App dort weitermachen, wo iOS uns angehalten hat.
    func resumeIfNeeded() { if case .failed = state { start(needsFaces: needsFaces) } }

    /// Läuft bis zum Ende oder bis zum Abbruch (für die Arbeit in der Nacht).
    func finishOvernight() async { if !isWorking { start(needsFaces: needsFaces) }; await task?.value }

    func reset() async {
        task?.cancel()
        await task?.value
        await indexer.reset()
        insights = [:]; clips = [:]; done = 0; revision += 1
    }

    private func run() async {
        guard !Task.isCancelled else { return }
        state = isPausedByUser ? .paused : .running
        pace = Pace(); remaining = nil
        do {
            // Als fertig gilt nur, was schon mit einzelnen Gesichtern und mit Bedeutung erfasst ist.
            let vectors = MeaningModel.isAvailable ? await Task.detached { VectorStore.shared.ids }.value : nil
            let known = Set(insights.values.filter { $0.boxes != nil && vectors?.contains($0.id) != false }.map(\.id))
            let videos = Set(clips.filter { v in vectors == nil || v.value.isEmpty || vectors!.contains(VideoClip.faceID(video: v.key, index: 0)) }.keys)
            try await indexer.run(needsFaces: needsFaces, known: known, knownVideos: videos, clipLimit: settings().clipLength, isBusy: { [weak self] in await self?.isShowing() ?? false },
                                  mayWork: { [weak self] in await self?.mayWork() ?? false }, report: { [weak self] in await self?.receive($0) })
            state = .done; remaining = nil
            BackgroundWork.shared.finish(.index, success: true)
        } catch is CancellationError {
        } catch {
            state = .failed(error.localizedDescription)
            BackgroundWork.shared.finish(.index, success: false)
        }
        revision += 1
    }

    private func mayWork() -> Bool { !isPausedByUser && (settings().indexDuringShow || !isShowing()) }

    private func receive(_ u: Indexer.Update) async {
        done = u.done; total = u.total; waiting = u.waiting
        for i in u.insights { insights[i.id] = i }
        for v in u.videos { clips[v.id] = v.clips }
        pace.add(done)
        remaining = pace.remaining(total - done)
        if total - done > 40, settings().backgroundWork { BackgroundWork.shared.request(.index, title: "Schöne Momente entdeckt deine Fotos", subtitle: "Wird vorbereitet …") }
        BackgroundWork.shared.update(.index, fraction: fraction, subtitle: "\(done.formatted()) von \(total.formatted())" + (remaining.map { " · \($0)" } ?? ""))
        if let c = u.clusters { await onClusters?(c); revision += 1 } else if done / 200 != (done - u.insights.count) / 200 { revision += 1 }
    }
}
