import Foundation

/// Entscheidet für jedes Bild, ob es trotz ausgeblendeter Menschen gezeigt werden darf.
/// Im Zweifel lautet die Antwort Nein.
struct Veil: Sendable, Equatable {
    /// Bildschirmfotos, die iOS nicht selbst als solche kennt.
    var screens: Set<String> = []
    /// Bei „Nur echte Kamerabilder“ alles, was nachweislich echt ist.
    var real: Set<String>?
    var isActive = false
    /// Bilder, auf denen eine ausgeblendete Person erkannt wurde.
    var blocked: Set<String> = []
    /// Wie viele bekannte Menschen auf einem Bild erkannt wurden.
    var known: [String: Int] = [:]
    /// Bei der eigenen Analyse sind ungeprüfte Bilder noch nicht sicher.
    var needsCheck = false
    /// Auch Bilder weglassen, auf denen jemand unerkannt bleibt.
    var isStrict = false

    /// - Parameter faces: Zahl der sichtbaren Gesichter, `nil` = noch nicht untersucht.
    func allows(_ id: String, faces: Int?) -> Bool {
        if screens.contains(id) { return false }
        if let real, !real.contains(id) { return false }
        guard isActive else { return true }
        if blocked.contains(id) { return false }
        let count = known[id] ?? 0
        if needsCheck {
            guard let faces else { return false }
            if faces > 0, count == 0 { return false }
        }
        if isStrict { guard let faces, faces <= count else { return false } }
        return true
    }
}
