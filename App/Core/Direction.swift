import Foundation

/// Übergänge zwischen zwei Folien. Die neue Folie legt sich immer über die alte – so entsteht nie eine schwarze Lücke.
enum SlideTransition: String, Codable, Titled {
    case fade, zoom, slide, iris, blur, flip, wipe, light, blinds, drop, heart, tiles, curtain, clock, diagonal, bubbles, swing, rise, star, stripes, prism
    case honeycomb, brush, ink, shutter, flash, snowfall, burst, spiral, wave, focus, clouds, ripple, blossom, keys, tilt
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
        case .clock: "Uhrzeiger"
        case .diagonal: "Diagonale"
        case .bubbles: "Seifenblasen"
        case .swing: "Schaukeln"
        case .rise: "Aufsteigen"
        case .star: "Sternblende"
        case .stripes: "Lichtstreifen"
        case .prism: "Farbenspiel"
        case .honeycomb: "Bienenwaben"
        case .brush: "Pinselstriche"
        case .ink: "Tintenkleckse"
        case .shutter: "Kamerablende"
        case .flash: "Blitzlicht"
        case .snowfall: "Flockenwirbel"
        case .burst: "Strahlenkranz"
        case .spiral: "Spirale"
        case .wave: "Welle"
        case .focus: "Scharfstellen"
        case .clouds: "Wolken"
        case .ripple: "Wasserringe"
        case .blossom: "Aufblühen"
        case .keys: "Klaviertasten"
        case .tilt: "Aufrichten"
        }
    }
    var duration: Double {
        switch self {
        case .fade, .blur: 1.8
        case .iris, .wipe, .light, .heart, .tiles, .curtain, .clock, .diagonal, .bubbles, .star, .stripes, .prism, .shutter, .burst, .flash: 1.5
        case .honeycomb, .brush, .ink, .snowfall, .spiral, .wave, .focus, .clouds, .ripple, .blossom, .keys: 1.9
        case .zoom, .flip, .tilt, .blinds, .swing, .rise: 1.3
        case .slide, .drop: 1.1
        }
    }

    static func matching(_ mood: Mood) -> [SlideTransition] {
        switch mood {
        case .calm: [.fade, .blur, .wipe, .diagonal, .rise, .clouds, .wave, .focus, .ripple]
        case .joyful: [.slide, .drop, .blinds, .zoom, .tiles, .bubbles, .swing, .honeycomb, .brush, .spiral, .burst, .keys]
        case .romantic: [.blur, .light, .fade, .heart, .stripes, .clouds, .focus, .blossom]
        case .adventure: [.zoom, .slide, .wipe, .flip, .diagonal, .clock, .rise, .shutter, .wave, .ink, .tilt]
        case .festive: [.light, .iris, .curtain, .tiles, .star, .prism, .bubbles, .burst, .flash, .snowfall, .keys]
        case .nostalgic: [.fade, .iris, .flip, .curtain, .clock, .stripes, .ink, .shutter, .ripple, .tilt]
        }
    }
}

enum PhotoEffect: String, Codable, Titled {
    case warm, film, noir, matte, glow, vivid, sepia, cinema, dream, sunset, pastel, silver, crisp, polaroid, lomo, moonlight
    var id: String { rawValue }
    var title: String {
        switch self {
        case .warm: "Goldenes Licht"
        case .film: "Analogfilm"
        case .noir: "Schwarz-Weiß"
        case .matte: "Matt"
        case .glow: "Weiches Leuchten"
        case .vivid: "Kräftige Farben"
        case .sepia: "Alte Fotografie"
        case .cinema: "Kinofarben"
        case .dream: "Traumlicht"
        case .sunset: "Abendrot"
        case .pastel: "Pastell"
        case .silver: "Silberdruck"
        case .crisp: "Klar und scharf"
        case .polaroid: "Sofortbild"
        case .lomo: "Schnappschuss"
        case .moonlight: "Mondlicht"
        }
    }

    static func matching(_ mood: Mood) -> [PhotoEffect] {
        switch mood {
        case .calm: [.matte, .noir, .dream, .pastel, .silver, .moonlight]
        case .joyful: [.vivid, .warm, .crisp, .pastel]
        case .romantic: [.glow, .warm, .dream, .sunset]
        case .adventure: [.vivid, .film, .cinema, .crisp, .lomo]
        case .festive: [.glow, .warm]
        case .nostalgic: [.film, .noir, .matte, .sepia, .silver, .polaroid]
        }
    }
}

/// Bewegte Stimmung über dem Bild.
enum Atmosphere: String, Codable, Titled {
    case lights, dust, leak, grain, snow, petals, fireflies, confetti, rain, stars, bubbles, leaves, hearts, aurora, sparks, fireworks, lanterns
    var id: String { rawValue }
    var title: String { switch self { case .lights: "Lichter"; case .dust: "Goldstaub"; case .leak: "Lichteinfall"; case .grain: "Filmkorn"; case .snow: "Schnee"; case .petals: "Blütenblätter"; case .fireflies: "Glühwürmchen"; case .confetti: "Konfetti"; case .rain: "Sommerregen"; case .stars: "Sternschnuppen"; case .bubbles: "Seifenblasen"; case .leaves: "Herbstlaub"; case .hearts: "Herzen"; case .fireworks: "Feuerwerk"; case .lanterns: "Himmelslaternen"; case .aurora: "Polarlicht"; case .sparks: "Kaminfunken" } }

    /// Diese Stimmungen legen sich deckend über das Bild, die übrigen bestehen nur aus Licht.
    var isSolid: Bool { [.petals, .confetti, .leaves, .hearts].contains(self) }

    static func matching(_ mood: Mood, tags: [String]) -> [Atmosphere] {
        if !Topic.snow.labels.isDisjoint(with: tags) { return [.snow] }
        if !Topic.flowers.labels.isDisjoint(with: tags) { return [.petals] }
        if tags.contains("bonfire") || tags.contains("fire") { return [.sparks, .fireflies] }
        if tags.contains("night_sky") { return [.stars, .aurora, .fireflies, .lanterns] }
        switch mood {
        case .calm: return [.dust, .aurora]
        case .joyful: return [.leak, .bubbles]
        case .romantic: return [.dust, .petals, .hearts, .lanterns]
        case .adventure: return [.leak, .leaves]
        case .festive: return [.lights, .confetti, .sparks, .fireworks]
        case .nostalgic: return [.grain, .dust, .leaves]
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
