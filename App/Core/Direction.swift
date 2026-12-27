import Foundation

/// Übergänge zwischen zwei Folien. Die neue Folie legt sich immer über die alte – so entsteht nie eine schwarze Lücke.
enum SlideTransition: String, Codable, Titled {
    case fade, zoom, slide, iris, blur, flip, wipe, light, blinds, drop, heart, tiles, curtain
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fade: "Überblenden"
        case .zoom: "Heranzoomen"
        case .slide: "Hineingleiten"
        case .iris: "Kreisblende"
        case .blur: "Traumblende"
        case .flip: "Aufklappen"
        case .wipe: "Weiches Wischen"
        case .light: "Lichtblitz"
        case .blinds: "Lamellen"
        case .drop: "Fallen lassen"
        case .heart: "Herzblende"
        case .tiles: "Kacheln"
        case .curtain: "Vorhang"
        }
    }
    var duration: Double {
        switch self {
        case .fade, .blur: 1.8
        case .iris, .wipe, .light, .heart, .tiles, .curtain: 1.5
        case .zoom, .flip, .blinds: 1.3
        case .slide, .drop: 1.1
        }
    }

    static func matching(_ mood: Mood) -> [SlideTransition] {
        switch mood {
        case .calm: [.fade, .blur, .wipe]
        case .joyful: [.slide, .drop, .blinds, .zoom, .tiles]
        case .romantic: [.blur, .light, .fade, .heart]
        case .adventure: [.zoom, .slide, .wipe, .flip]
        case .festive: [.light, .iris, .curtain, .tiles]
        case .nostalgic: [.fade, .iris, .flip, .curtain]
        }
    }
}

enum PhotoEffect: String, Codable, Titled {
    case warm, film, noir, matte, glow, vivid
    var id: String { rawValue }
    var title: String {
        switch self {
        case .warm: "Goldenes Licht"
        case .film: "Analogfilm"
        case .noir: "Schwarz-Weiß"
        case .matte: "Matt"
        case .glow: "Weiches Leuchten"
        case .vivid: "Kräftige Farben"
        }
    }

    static func matching(_ mood: Mood) -> [PhotoEffect] {
        switch mood {
        case .calm: [.matte, .noir]
        case .joyful: [.vivid, .warm]
        case .romantic: [.glow, .warm]
        case .adventure: [.vivid, .film]
        case .festive: [.glow, .warm]
        case .nostalgic: [.film, .noir, .matte]
        }
    }
}

/// Bewegte Stimmung über dem Bild.
enum Atmosphere: String, Codable, Titled {
    case lights, dust, leak, grain, snow
    var id: String { rawValue }
    var title: String { switch self { case .lights: "Lichter"; case .dust: "Goldstaub"; case .leak: "Lichteinfall"; case .grain: "Filmkorn"; case .snow: "Schnee" } }

    static func matching(_ mood: Mood, tags: [String]) -> Atmosphere {
        if !Topic.snow.labels.isDisjoint(with: tags) { return .snow }
        switch mood {
        case .calm: return .dust
        case .joyful: return .leak
        case .romantic: return .dust
        case .adventure: return .leak
        case .festive: return .lights
        case .nostalgic: return .grain
        }
    }
}

enum Director {
    /// Wählt aus dem Erlaubten etwas Passendes und wiederholt sich dabei nicht direkt.
    static func pick<T: Hashable>(_ allowed: Set<T>, preferring wanted: [T], avoiding last: [T]) -> T? {
        guard !allowed.isEmpty else { return nil }
        let fresh = allowed.subtracting(last)
        let fitting = wanted.filter { fresh.contains($0) }
        return fitting.randomElement() ?? wanted.filter { allowed.contains($0) && $0 != last.last }.randomElement() ?? fresh.randomElement() ?? allowed.randomElement()
    }
}
