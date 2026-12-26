import BackgroundTasks
import UIKit

/// Lässt Indexierung und Modell-Download weiterlaufen, wenn die App in den Hintergrund geht.
/// iOS zeigt dafür selbst einen Fortschrittsbalken an. Lehnt das System ab, geht es beim nächsten Öffnen weiter.
@MainActor final class BackgroundWork {
    static let shared = BackgroundWork()
    enum Kind: String, CaseIterable { case index, gemma }

    private static let night = "de.schoenemomente.app.nacht"
    private var running: [Kind: BGContinuedProcessingTask] = [:]
    private var registered: Set<Kind> = []
    private var wanted: Set<Kind> = []
    /// Wird nachts beim Laden aufgerufen und endet, wenn die Arbeit getan ist.
    var nightJob: (() async -> Void)?

    private func identifier(_ kind: Kind) -> String { "de.schoenemomente.app.\(kind.rawValue)" }

    /// Muss vor dem Ende des App-Starts laufen.
    func register() {
        let allowed = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
        for kind in Kind.allCases where allowed.contains(identifier(kind)) {
            let ok = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier(kind), using: .main) { task in
                MainActor.assumeIsolated { BackgroundWork.shared.begin(task, kind) }
            }
            if ok { registered.insert(kind) }
        }
        if allowed.contains(Self.night) {
            BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.night, using: .main) { task in
                MainActor.assumeIsolated { BackgroundWork.shared.runNight(task) }
            }
        }
    }

    private func begin(_ task: BGTask, _ kind: Kind) {
        guard let task = task as? BGContinuedProcessingTask, wanted.contains(kind) else { task.setTaskCompleted(success: true); return }
        task.progress.totalUnitCount = 1000
        running[kind] = task
        task.expirationHandler = { Task { @MainActor in BackgroundWork.shared.finish(kind, success: false) } }
    }

    func request(_ kind: Kind, title: String, subtitle: String) {
        guard registered.contains(kind), !wanted.contains(kind), UIApplication.shared.applicationState != .background else { return }
        let r = BGContinuedProcessingTaskRequest(identifier: identifier(kind), title: title, subtitle: subtitle)
        if (try? BGTaskScheduler.shared.submit(r)) != nil { wanted.insert(kind) }
    }

    func update(_ kind: Kind, fraction: Double, subtitle: String) {
        guard let task = running[kind] else { return }
        task.progress.completedUnitCount = max(task.progress.completedUnitCount, Int64(fraction * 1000))
        task.updateTitle(task.title, subtitle: subtitle)
    }

    func finish(_ kind: Kind, success: Bool) {
        wanted.remove(kind)
        running.removeValue(forKey: kind)?.setTaskCompleted(success: success)
    }

    /// Meldet Restarbeit für die Nacht an, wenn das iPhone lädt.
    func scheduleNight() {
        let r = BGProcessingTaskRequest(identifier: Self.night)
        r.requiresExternalPower = true
        r.requiresNetworkConnectivity = true
        try? BGTaskScheduler.shared.submit(r)
    }

    private func runNight(_ task: BGTask) {
        let job = Task { await nightJob?(); task.setTaskCompleted(success: !Task.isCancelled) }
        task.expirationHandler = { job.cancel() }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        BackgroundWork.shared.register()
        ModelDownload.shared.reconnect()
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        ModelDownload.shared.systemHandler = completionHandler
        ModelDownload.shared.reconnect()
    }
}
