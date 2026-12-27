import Foundation

/// Gemerkter Stand einer Show: was schon gesehen wurde und wo es weitergeht.
struct ShowSession: Codable, Identifiable, Equatable {
    var source: ShowSource
    var title: String
    var seen: Set<String> = []
    /// Fotos der letzten Folie, damit es genau dort weitergeht.
    var last: [String] = []
    var total = 0
    var rounds = 0
    var date = Date.now
    var id: String { source.key }
    var fraction: Double { total > 0 ? min(1, Double(seen.count) / Double(total)) : 0 }

    mutating func markSeen(_ ids: [String], showing: [String]? = nil, at date: Date = .now) { seen.formUnion(ids); last = showing ?? ids; self.date = date }
    mutating func restart() { seen = []; last = [] }
}

/// Bewahrt die letzten Shows dauerhaft auf.
@MainActor @Observable final class SessionStore {
    private(set) var sessions: [ShowSession] = []
    private(set) var blocked: Set<String> = []
    private struct File: Codable { var sessions: [ShowSession]; var blocked: Set<String> }
    private let url: URL
    private let writer = DiskWriter()
    private var pending: Task<Void, Never>?

    init(url: URL = .applicationSupportDirectory.appending(path: "Verlauf.json")) {
        self.url = url
        if let d = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(File.self, from: d) { sessions = f.sessions; blocked = f.blocked }
    }

    func session(for source: ShowSource) -> ShowSession? { sessions.first { $0.id == source.key } }

    func update(_ s: ShowSession) {
        sessions.removeAll { $0.id == s.id }
        sessions.insert(s, at: 0)
        if sessions.count > 12 { sessions.removeLast(sessions.count - 12) }
        // Höchstens alle paar Sekunden schreiben; beim Verlassen der App sofort.
        guard pending == nil else { return }
        pending = Task { try? await Task.sleep(for: .seconds(4)); guard !Task.isCancelled else { return }; await save() }
    }

    func remove(_ id: String) { sessions.removeAll { $0.id == id }; Task { await save() } }
    func block(_ ids: [String]) { blocked.formUnion(ids); Task { await save() } }
    func unblock(_ ids: [String]) { blocked.subtract(ids); Task { await save() } }
    func unblockAll() { blocked = []; Task { await save() } }

    func save() async {
        pending?.cancel(); pending = nil
        await writer.write(File(sessions: sessions, blocked: blocked), to: url)
    }
}

/// Schreibt nacheinander und nie auf dem Hauptthread.
actor DiskWriter {
    func write<T: Encodable>(_ value: T, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}
