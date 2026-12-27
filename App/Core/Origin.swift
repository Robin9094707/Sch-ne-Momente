import Foundation

/// Welche Bilder überhaupt vorkommen dürfen.
enum Realness: String, Codable, Titled {
    case all, camera, iphone
    var id: String { rawValue }
    var title: String { switch self { case .all: "Alles außer Bildschirmfotos"; case .camera: "Nur echte Kamerabilder"; case .iphone: "Nur mit dem iPhone aufgenommen" } }
    var explanation: String {
        switch self {
        case .all: "Auch Bilder aus WhatsApp, dem Internet und anderen Apps. Bildschirmfotos und Bildschirmaufnahmen bleiben draußen."
        case .camera: "Nur Bilder und Filme, die nachweislich mit einer Kamera aufgenommen wurden. Gespeicherte Bilder aus WhatsApp und dem Internet verschwinden überall in der App."
        case .iphone: "Nur Bilder und Filme, bei denen ein iPhone oder iPad als Kamera erkannt wird, also auch welche, die Freunde dir per AirDrop geschickt haben."
        }
    }
}

/// Woher ein Bild stammt. Im Zweifel `unsure`: Es erscheint dann nur, wenn alles erlaubt ist.
enum PhotoOrigin: String, Codable, Sendable {
    case iphone, camera, screen, other, unsure

    struct Clues: Sendable {
        var name = ""
        /// Live-Foto, Porträt, Panorama, Zeitlupe oder Zeitraffer: Das kann nur die Kamera.
        var isSpecial = false
        var isVideo = false
        var width = 0
        var height = 0
        var hasPlace = false
        /// Kamera laut Datei. `nil` = Original liegt nicht auf dem Gerät, leer = keine Angabe.
        var make: String?
    }

    /// Reicht schon der Name, muss die Datei nicht gelesen werden.
    static func needsFile(_ c: Clues) -> Bool { !c.isVideo && [.unsure, .other].contains(guess(c)) && !isScreen(c) && !c.name.lowercased().hasSuffix(".png") }

    static func guess(_ c: Clues) -> PhotoOrigin {
        let name = c.name.lowercased()
        if ["rpreplay", "screenrecording", "screen recording", "bildschirmaufnahme", "bildschirmfoto", "screenshot", "screen shot"].contains(where: name.hasPrefix) { return .screen }
        if let make = c.make?.lowercased(), !make.isEmpty { return make.contains("apple") ? .iphone : .camera }
        if c.isSpecial { return .iphone }
        if c.make != nil { return isScreen(c) ? .screen : .other }
        let isPhone = name.range(of: #"^img_e?\d{4,5}\."#, options: .regularExpression) != nil
        if isPhone, [".heic", ".mov", ".dng"].contains(where: name.hasSuffix) { return .iphone }
        if name.range(of: #"^(_?dsc[nf_]?|_mg_|p\d{7}|pxl_|gopr|gx\d|dji_|mvimg_|\d{8}_\d{6})"#, options: .regularExpression) != nil { return .camera }
        if name.range(of: #"-wa\d+|whatsapp|fb_img|instagram|telegram|^image|^[0-9a-f]{8}-[0-9a-f]{4}-"#, options: .regularExpression) != nil { return .other }
        if isScreen(c) { return .screen }
        if c.hasPlace { return .camera }
        return name.hasSuffix(".png") || name.hasSuffix(".gif") || name.hasSuffix(".webp") || c.isVideo ? .other : .unsure
    }

    /// Bildschirmgrößen aller iPhones, Breite zu Höhe.
    private static let screens: [Int: Int] = [640: 1136, 750: 1334, 828: 1792, 1125: 2436, 1170: 2532, 1179: 2556, 1206: 2622, 1242: 2688, 1260: 2736, 1284: 2778, 1290: 2796, 1320: 2868]
    private static func isScreen(_ c: Clues) -> Bool { !c.isVideo && (screens[c.width] == c.height || (c.width == 1242 && c.height == 2208)) }

    func fits(_ r: Realness) -> Bool {
        switch r {
        case .all: self != .screen
        case .camera: self == .iphone || self == .camera
        case .iphone: self == .iphone
        }
    }
}
