import SwiftUI

/// Farbwelt der ganzen App, auch auf dem Fernseher.
enum ColorWorld: String, Codable, Titled {
    case gold, rose, ocean, forest, mono
    var id: String { rawValue }
    var title: String { switch self { case .gold: "Goldene Stunde"; case .rose: "Rosenquarz"; case .ocean: "Tiefsee"; case .forest: "Waldlicht"; case .mono: "Graphit" } }
    var accent: Color {
        switch self {
        case .gold: Color(red: 1, green: 0.78, blue: 0.5)
        case .rose: Color(red: 1, green: 0.71, blue: 0.76)
        case .ocean: Color(red: 0.55, green: 0.85, blue: 1)
        case .forest: Color(red: 0.74, green: 0.91, blue: 0.62)
        case .mono: Color(red: 0.93, green: 0.92, blue: 0.9)
        }
    }
    var night: [Color] {
        func c(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
        return switch self {
        case .gold: [c(0.10, 0.07, 0.14), c(0.24, 0.11, 0.20), c(0.42, 0.20, 0.20), c(0.06, 0.06, 0.13)]
        case .rose: [c(0.12, 0.06, 0.13), c(0.28, 0.10, 0.23), c(0.45, 0.18, 0.32), c(0.08, 0.05, 0.12)]
        case .ocean: [c(0.03, 0.08, 0.16), c(0.05, 0.16, 0.29), c(0.07, 0.30, 0.42), c(0.03, 0.05, 0.13)]
        case .forest: [c(0.05, 0.10, 0.09), c(0.09, 0.19, 0.15), c(0.20, 0.32, 0.18), c(0.04, 0.07, 0.08)]
        case .mono: [c(0.07, 0.07, 0.08), c(0.13, 0.13, 0.15), c(0.22, 0.22, 0.24), c(0.04, 0.04, 0.05)]
        }
    }
}

@Observable final class Look: @unchecked Sendable {
    static let shared = Look()
    var world = ShowSettings.load().world
}

enum Theme {
    static var gold: Color { Look.shared.world.accent }
    static var night: [Color] { Look.shared.world.night }
    /// Lässt Titelbilder unten weich in den Hintergrund übergehen.
    static var fade: LinearGradient { LinearGradient(stops: [.init(color: .black, location: 0.72), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
}

/// Fertige Abende mit einem Tipp. Deine eigenen Einstellungen bleiben dabei unverändert.
enum Program: String, Codable, Titled {
    case cinema, fireside, party, gallery, quiz, journey
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cinema: "Kinoabend"
        case .fireside: "Kaminabend"
        case .party: "Partymodus"
        case .gallery: "Kunstgalerie"
        case .quiz: "Quizabend"
        case .journey: "Zeitreise"
        }
    }
    var detail: String {
        switch self {
        case .cinema: "Große Bilder, Filme, viel Gefühl"
        case .fireside: "Langsam, warm und leise"
        case .party: "Schnell, bunt, viele Bilder"
        case .gallery: "Gerahmt und ohne viele Worte"
        case .quiz: "Wer erkennt es zuerst?"
        case .journey: "Von früher bis heute"
        }
    }
    var symbol: String {
        switch self {
        case .cinema: "popcorn.fill"
        case .fireside: "fireplace.fill"
        case .party: "party.popper.fill"
        case .gallery: "photo.artframe"
        case .quiz: "questionmark.bubble.fill"
        case .journey: "clock.arrow.circlepath"
        }
    }
    var colors: [Color] {
        switch self {
        case .cinema: [Color(red: 0.55, green: 0.10, blue: 0.16), Color(red: 0.16, green: 0.03, blue: 0.09)]
        case .fireside: [Color(red: 0.80, green: 0.38, blue: 0.14), Color(red: 0.25, green: 0.08, blue: 0.08)]
        case .party: [Color(red: 0.85, green: 0.22, blue: 0.55), Color(red: 0.30, green: 0.12, blue: 0.62)]
        case .gallery: [Color(red: 0.38, green: 0.36, blue: 0.34), Color(red: 0.10, green: 0.10, blue: 0.11)]
        case .quiz: [Color(red: 0.10, green: 0.50, blue: 0.62), Color(red: 0.08, green: 0.13, blue: 0.38)]
        case .journey: [Color(red: 0.36, green: 0.52, blue: 0.30), Color(red: 0.07, green: 0.18, blue: 0.20)]
        }
    }

    func applied(to base: ShowSettings) -> ShowSettings {
        var s = base
        switch self {
        case .cinema:
            s.styles = [.cinema, .hero, .film]; s.photosPerCollage = 0; s.duration = 14; s.videos = .often; s.mapFlights = .often
            s.transitions = [.fade, .blur, .light, .wipe]; s.effectFrequency = .rare; s.specialFrequency = .off; s.titles = true
        case .fireside:
            s.styles = [.hero, .prints, .gallery, .cinema]; s.duration = 22; s.transitions = [.fade, .blur]; s.atmosphere = .often; s.evening = .on
            s.effectFrequency = .normal; s.effects = [.warm, .glow, .film]; s.volume = min(base.volume, 0.4); s.videos = .rare; s.specialFrequency = .off
        case .party:
            s.styles = [.mosaic, .film, .carousel, .prints]; s.photosPerCollage = 0; s.duration = 6; s.order = .random; s.videos = .often; s.mapFlights = .off
            s.transitions = [.slide, .drop, .tiles, .blinds, .zoom, .heart]; s.effectFrequency = .normal; s.effects = [.vivid]; s.atmosphere = .often; s.evening = .off
        case .gallery:
            s.styles = [.gallery]; s.duration = 20; s.transitions = [.fade, .curtain]; s.effectFrequency = .off; s.atmosphere = .off; s.mapFlights = .off; s.videos = .off; s.specialFrequency = .off
        case .quiz:
            s.specials = [.quiz]; s.specialFrequency = .often; s.duration = 9; s.order = .random; s.info = .always; s.videos = .off; s.mapFlights = .off
        case .journey:
            s.order = .oldest; s.titles = true; s.specials = [.compare, .years]; s.specialFrequency = .normal; s.mapFlights = .often
        }
        return s
    }
}
