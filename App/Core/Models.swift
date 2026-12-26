import Photos
import SwiftUI

enum CollageStyle: String, Codable, CaseIterable, Identifiable {
    case mosaic, hero, prints, editorial
    var id: String { rawValue }
    var title: String {
        switch self {
        case .mosaic: "Mosaik"
        case .hero: "Großes Bild"
        case .prints: "Fotoabzüge"
        case .editorial: "Magazin"
        }
    }
    var symbol: String {
        switch self {
        case .mosaic: "rectangle.3.group"
        case .hero: "photo"
        case .prints: "photo.stack"
        case .editorial: "text.below.photo"
        }
    }
}

enum ShowOrder: String, Codable, CaseIterable, Identifiable {
    case story, random, oldest, newest, today
    var id: String { rawValue }
    var title: String {
        switch self {
        case .story: "Momente, gemischt"
        case .random: "Bunt gemischt"
        case .oldest: "Von früher bis heute"
        case .newest: "Neueste zuerst"
        case .today: "Um diese Jahreszeit"
        }
    }
}

enum InfoMode: String, Codable, CaseIterable, Identifiable {
    case always, sometimes, off
    var id: String { rawValue }
    var title: String { switch self { case .always: "Immer"; case .sometimes: "Zwischendurch"; case .off: "Aus" } }
}

enum AIProvider: String, Codable, CaseIterable, Identifiable {
    case off, apple, gemma
    var id: String { rawValue }
    var title: String { switch self { case .off: "Aus"; case .apple: "Apple Intelligence"; case .gemma: "Google Gemma" } }
}

enum MusicMode: String, Codable, CaseIterable, Identifiable {
    case auto, single, own, external, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: "Passend zu den Bildern"
        case .single: "Ein Stück"
        case .own: "Eigene Dateien"
        case .external: "Musik-App weiterlaufen lassen"
        case .off: "Ohne Musik"
        }
    }
}

enum PeopleSource: String, Codable, CaseIterable, Identifiable {
    case auto, analysis
    var id: String { rawValue }
    var title: String { switch self { case .auto: "Apple Fotos, sonst eigene Analyse"; case .analysis: "Immer eigene Analyse" } }
}

struct ShowSettings: Codable, Equatable {
    var photosPerCollage = 0 // 0 = automatisch
    var duration = 12.0
    var styles: Set<CollageStyle> = Set(CollageStyle.allCases)
    var order = ShowOrder.story
    var info = InfoMode.always
    var showPlaces = true
    var showCamera = true
    var ai = AIProvider.apple
    var music = MusicMode.auto
    var track = Track.goldenestunde
    var volume = 0.6
    var peopleSource = PeopleSource.auto

    static func load() -> ShowSettings {
        UserDefaults.standard.data(forKey: "settings").flatMap { try? JSONDecoder().decode(ShowSettings.self, from: $0) } ?? ShowSettings()
    }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "settings") }
}

struct Person: Identifiable, Hashable {
    let id: String
    var name: String?
    var count: Int
    var keyAsset: PHAsset?
    /// Normiert, Ursprung unten links (Vision-Konvention).
    var keyFace: CGRect
}

enum ShowSource: Hashable {
    case people, all, favorites, album(String), picked
}

struct SlideItem: Identifiable {
    let asset: PHAsset
    let image: UIImage
    let focus: CGRect?
    var id: String { asset.localIdentifier }
    var aspect: CGFloat { image.size.width / max(image.size.height, 1) }
}

struct Caption: Equatable { var title: String; var text: String }

struct SlideInfo {
    var title = ""
    var subtitle = ""
    var camera: String?
}

@MainActor @Observable final class Slide: Identifiable {
    let id = UUID()
    let items: [SlideItem]
    let style: CollageStyle
    let seed: UInt64
    let backdrop: UIImage?
    let tone: Tone
    let showsInfo: Bool
    var info: SlideInfo
    var caption: Caption?
    @ObservationIgnored private var layouts: [String: [CGRect]] = [:]

    init(items: [SlideItem], style: CollageStyle, seed: UInt64, backdrop: UIImage?, tone: Tone, showsInfo: Bool, info: SlideInfo) {
        self.items = items; self.style = style; self.seed = seed
        self.backdrop = backdrop; self.tone = tone; self.showsInfo = showsInfo; self.info = info
    }

    func layout(in size: CGSize, gap: CGFloat, margin: CGFloat) -> [CGRect] {
        let key = "\(Int(size.width))x\(Int(size.height))-\(Int(gap * 10))-\(Int(margin))"
        if let hit = layouts[key] { return hit }
        let rects = LayoutEngine.mosaic(items: items.map { LayoutItem(aspect: $0.aspect, focus: $0.focus) }, in: size, gap: gap, margin: margin, seed: seed)
        layouts[key] = rects
        return rects
    }
}

/// Durchschnittliche Farbstimmung eines Fotos.
struct Tone {
    var red = 0.4, green = 0.35, blue = 0.3
    var brightness: Double { 0.3 * red + 0.59 * green + 0.11 * blue }
    var warmth: Double { red - blue }
}
