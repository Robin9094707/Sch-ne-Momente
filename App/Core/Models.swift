import CoreLocation
import Photos
import SwiftUI

// MARK: Auswahlmöglichkeiten

protocol Titled: CaseIterable, Identifiable, Hashable { var title: String { get } }

enum CollageStyle: String, Codable, Titled {
    case mosaic, hero, prints, editorial, film, gallery, postcard, carousel, cinema, slices, ring, fan, line, book, float, spotlight
    var id: String { rawValue }
    var title: String {
        switch self {
        case .mosaic: "Mosaik"
        case .hero: "Großes Bild"
        case .prints: "Fotoabzüge"
        case .editorial: "Magazin"
        case .film: "Filmstreifen"
        case .gallery: "Galerie"
        case .postcard: "Postkarte"
        case .carousel: "Karussell"
        case .cinema: "Kino"
        case .slices: "Schräge Bahnen"
        case .ring: "Bilderkreis"
        case .fan: "Fächer"
        case .line: "Wäscheleine"
        case .book: "Fotoalbum"
        case .float: "Schwebende Bilder"
        case .spotlight: "Im Rampenlicht"
        }
    }
    var symbol: String {
        switch self {
        case .mosaic: "rectangle.3.group"
        case .hero: "photo"
        case .prints: "photo.stack"
        case .editorial: "text.below.photo"
        case .film: "film"
        case .gallery: "photo.artframe"
        case .postcard: "envelope.fill"
        case .carousel: "square.stack.3d.down.right"
        case .cinema: "popcorn.fill"
        case .slices: "line.3.horizontal.decrease"
        case .ring: "circle.hexagongrid.fill"
        case .fan: "rectangle.on.rectangle.angled"
        case .line: "point.topleft.down.to.point.bottomright.curvepath"
        case .book: "book.fill"
        case .float: "square.3.layers.3d"
        case .spotlight: "light.max"
        }
    }
}

enum ShowOrder: String, Codable, Titled {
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

enum InfoMode: String, Codable, Titled {
    case always, sometimes, off
    var id: String { rawValue }
    var title: String { switch self { case .always: "Immer"; case .sometimes: "Zwischendurch"; case .off: "Aus" } }
}

/// Wie oft etwas vorkommt (Effekte, Kartenflüge, Videos).
enum Frequency: String, Codable, Titled {
    case off, rare, normal, often
    var id: String { rawValue }
    var title: String { switch self { case .off: "Aus"; case .rare: "Selten"; case .normal: "Manchmal"; case .often: "Oft" } }
    var chance: Double { switch self { case .off: 0; case .rare: 0.15; case .normal: 0.35; case .often: 0.7 } }
    /// Mindestabstand in Collagen, zum Beispiel zwischen zwei Videos.
    var spacing: Int { switch self { case .off: .max; case .rare: 14; case .normal: 7; case .often: 3 } }
}

enum AIProvider: String, Codable, Titled {
    case off, apple, gemma
    var id: String { rawValue }
    var title: String { switch self { case .off: "Aus"; case .apple: "Apple Intelligence"; case .gemma: "Google Gemma" } }
}

enum CaptionVoice: String, Codable, Titled {
    case names, you, neutral
    var id: String { rawValue }
    var title: String { switch self { case .names: "Mit Namen, sonst „ihr“"; case .you: "Immer „ihr“ und „euch“"; case .neutral: "Ohne Anrede" } }
}

enum CaptionTone: String, Codable, Titled {
    case warm, funny, poetic, short
    var id: String { rawValue }
    var title: String { switch self { case .warm: "Herzlich"; case .funny: "Humorvoll"; case .poetic: "Poetisch"; case .short: "Kurz und klar" } }
    var instruction: String {
        switch self {
        case .warm: "Schreibe herzlich und vertraut, wie in einem liebevoll geführten Familienalbum."
        case .funny: "Schreibe mit liebevollem Augenzwinkern, nie spöttisch."
        case .poetic: "Schreibe bildhaft und ruhig, ohne Kitsch."
        case .short: "Schreibe knapp und klar."
        }
    }
}

enum MusicMode: String, Codable, Titled {
    case auto, single, own, external, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: "Passend zur Stimmung"
        case .single: "Ein Stück"
        case .own: "Eigene Dateien"
        case .external: "Musik-App weiterlaufen lassen"
        case .off: "Ohne Musik"
        }
    }
}

enum PeopleSource: String, Codable, Titled {
    case auto, analysis
    var id: String { rawValue }
    var title: String { switch self { case .auto: "Apple Fotos, sonst eigene Analyse"; case .analysis: "Immer eigene Analyse" } }
}

enum TextSize: String, Codable, Titled {
    case small, normal, large
    var id: String { rawValue }
    var title: String { switch self { case .small: "Klein"; case .normal: "Normal"; case .large: "Groß" } }
    var factor: CGFloat { switch self { case .small: 0.82; case .normal: 1; case .large: 1.25 } }
}

/// Stimmung eines Augenblicks. Bestimmt Übergang, Effekt, Atmosphäre und Musik.
enum Mood: String, Codable, Titled {
    case calm, joyful, romantic, adventure, festive, nostalgic
    var id: String { rawValue }
    var title: String {
        switch self {
        case .calm: "ruhig"
        case .joyful: "fröhlich"
        case .romantic: "romantisch"
        case .adventure: "abenteuerlich"
        case .festive: "festlich"
        case .nostalgic: "nostalgisch"
        }
    }

    init?(word: String) {
        let w = word.lowercased()
        guard let hit = Mood.allCases.first(where: { w.contains($0.title.prefix(5)) }) else { return nil }
        self = hit
    }

    /// Schätzung ohne KI – aus Bildinhalt, Licht und Alter der Aufnahme.
    static func guess(tags: [String], tone: Tone, date: Date?) -> Mood {
        let t = Set(tags)
        func has(_ topic: Topic) -> Bool { !t.isDisjoint(with: topic.labels) }
        if has(.party) || has(.christmas) { return .festive }
        if has(.sunset) { return .romantic }
        if has(.mountains) || has(.snow) || has(.city) { return .adventure }
        if has(.beach) || has(.animals) { return .joyful }
        let years = date.map { Calendar.current.dateComponents([.year], from: $0, to: .now).year ?? 0 } ?? 0
        if years >= 8 { return .nostalgic }
        if tone.brightness < 0.28 { return .calm }
        return tone.warmth > 0.14 ? .romantic : tone.brightness > 0.5 ? .joyful : .calm
    }
}

/// Besondere Folien zwischen den Collagen.
enum Special: String, Codable, Titled {
    case compare, quiz, years, puzzle, numbers
    var id: String { rawValue }
    /// So viele Folien liegen mindestens zwischen zwei gleichen Arten.
    var distance: Int { switch self { case .quiz: 10; case .puzzle, .compare: 18; case .years: 50; case .numbers: 100 } }
    var title: String { switch self { case .compare: "Damals und heute"; case .quiz: "Quizfragen"; case .years: "Ein Mensch durch die Jahre"; case .puzzle: "Bilderrätsel"; case .numbers: "Eure Geschichte in Zahlen" } }
}

enum Evening: String, Codable, Titled {
    case off, auto, on
    var id: String { rawValue }
    var title: String { switch self { case .off: "Aus"; case .auto: "Ab 21 Uhr"; case .on: "Immer" } }
    func isOn(hour: Int = Calendar.current.component(.hour, from: .now)) -> Bool { self == .on || (self == .auto && (hour >= 21 || hour < 6)) }
}

/// Wie viel sich in der App bewegen darf.
enum Motion: String, Codable, Titled {
    case calm, balanced, full
    var id: String { rawValue }
    var title: String { switch self { case .calm: "Sparsam"; case .balanced: "Ausgewogen"; case .full: "Volle Pracht" } }
}

enum ScreenCorner: String, Codable, Titled {
    case off, topLeft, topRight, bottomRight
    var id: String { rawValue }
    var title: String { switch self { case .off: "Aus"; case .topLeft: "Oben links"; case .topRight: "Oben rechts"; case .bottomRight: "Unten rechts" } }
    var alignment: Alignment { switch self { case .off, .topRight: .topTrailing; case .topLeft: .topLeading; case .bottomRight: .bottomTrailing } }
}

enum TextSide: String, Codable, Titled {
    case left, center, right
    var id: String { rawValue }
    var title: String { switch self { case .left: "Links"; case .center: "Mitte"; case .right: "Rechts" } }
    var frame: Alignment { switch self { case .left: .leading; case .center: .center; case .right: .trailing } }
    var column: HorizontalAlignment { switch self { case .left: .leading; case .center: .center; case .right: .trailing } }
    var lines: TextAlignment { switch self { case .left: .leading; case .center: .center; case .right: .trailing } }
}

enum TextBack: String, Codable, Titled {
    case shade, glass, none
    var id: String { rawValue }
    var title: String { switch self { case .shade: "Weicher Schatten"; case .glass: "Glastafel"; case .none: "Nur Schrift" } }
}

enum TextFont: String, Codable, Titled {
    case serif, modern, rounded, script
    var id: String { rawValue }
    var title: String { switch self { case .serif: "Klassisch"; case .modern: "Modern"; case .rounded: "Rund"; case .script: "Handschrift" } }
    var design: Font.Design { switch self { case .serif, .script: .serif; case .modern: .default; case .rounded: .rounded } }
    /// Überschrift in dieser Schrift.
    func heading(_ size: CGFloat) -> Font { self == .script ? .custom("SnellRoundhand-Bold", size: size * 1.18) : .system(size: size, weight: .semibold, design: design) }
}

enum ScreenFrame: String, Codable, Titled {
    case none, glow, mat, gold
    var id: String { rawValue }
    var title: String { switch self { case .none: "Randlos"; case .glow: "Leuchtender Rand"; case .mat: "Passepartout"; case .gold: "Goldrahmen" } }
    /// Anteil der Bildschirmbreite, den der Rahmen auf jeder Seite einnimmt.
    var width: Double { switch self { case .none: 0; case .glow: 0.03; case .mat: 0.045; case .gold: 0.032 } }
}

enum IdleScreen: String, Codable, Titled {
    case photos, clock, wall
    var id: String { rawValue }
    var title: String { switch self { case .photos: "Lieblingsbilder"; case .clock: "Große Uhr"; case .wall: "Bilderwand" } }
}

// MARK: Einstellungen

struct ShowSettings: Codable, Equatable {
    var photosPerCollage = 0 // 0 = automatisch
    var duration = 12.0
    var styles: Set<CollageStyle> = Set(CollageStyle.allCases)
    var order = ShowOrder.story
    var smartSelection = true
    var skipDocuments = true
    var fromYear = 0
    var toYear = 0

    var transitions: Set<SlideTransition> = Set(SlideTransition.allCases)
    var moodDirects = true
    var effects: Set<PhotoEffect> = Set(PhotoEffect.allCases)
    var effectFrequency = Frequency.rare
    var atmosphere = Frequency.normal
    var depth = true
    var zoom = 1.0

    var info = InfoMode.always
    var showPlaces = true
    var showCamera = true
    var showClock = false
    var textSize = TextSize.normal
    var mapFlights = Frequency.normal
    var miniMap = true

    var videos = Frequency.normal
    var clipLength = 8.0
    var clipSound = true

    var ai = AIProvider.apple
    var voice = CaptionVoice.names
    var captionTone = CaptionTone.warm

    var music = MusicMode.auto
    var track = Track.goldenestunde
    var volume = 0.6

    var peopleSource = PeopleSource.auto
    var backgroundWork = true
    var version = 7
    /// Welche Bilder überhaupt vorkommen dürfen.
    var realness = Realness.all
    /// Von fast gleichen Bildern nur das schönste zeigen.
    var skipSimilar = true
    var titles = true
    var specials: Set<Special> = Set(Special.allCases)
    var specialFrequency = Frequency.rare
    var livePhotos = true
    var evening = Evening.off
    var tvMargin = 0.0
    var tvTextSize = TextSize.normal
    var world = ColorWorld.gold
    var reminders = false
    var indexDuringShow = true
    var onBeat = true
    var keepPlaying = true
    var liveAmount = Frequency.normal

    /// Stärke des Glases von 0 (aus) bis 1 (kristallklar).
    var glass = 0.5
    var motion = Motion.balanced
    var atmospheres: Set<Atmosphere> = Set(Atmosphere.allCases)
    var ideas = true

    var tvClock = ScreenCorner.off
    var tvDate = true
    var tvProgress = false
    var tvTrack = true
    var tvSide = TextSide.left
    var tvBack = TextBack.shade
    var tvFont = TextFont.serif
    var tvFrame = ScreenFrame.none
    var tvIdle = IdleScreen.photos
    /// Eine Stimmung, die den ganzen Abend über allen Bildern liegt. Höchstens eine.
    var tvAlways: Set<Atmosphere> = []
    var tvMessage = ""
    var tvBrightness = 1.0

    /// Neue Felder bekommen ihren Standardwert, alte Einstellungen bleiben bei Updates erhalten.
    static func decode(_ data: Data) -> ShowSettings {
        let fresh = ShowSettings()
        guard let saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let base = try? JSONEncoder().encode(fresh), var merged = (try? JSONSerialization.jsonObject(with: base)) as? [String: Any] else { return fresh }
        for (key, value) in saved where merged[key] != nil {
            var attempt = merged
            attempt[key] = value
            // Nur übernehmen, was heute noch gültig ist.
            if let d = try? JSONSerialization.data(withJSONObject: attempt), (try? JSONDecoder().decode(ShowSettings.self, from: d)) != nil { merged = attempt }
        }
        guard var out = (try? JSONSerialization.data(withJSONObject: merged)).flatMap({ try? JSONDecoder().decode(ShowSettings.self, from: $0) }) else { return fresh }
        if saved["version"] == nil {
            // Wer vor Version 3 alles eingeschaltet hatte, bekommt auch die neuen Stile und Übergänge.
            if out.styles.isSuperset(of: [.mosaic, .hero, .prints, .editorial, .film, .gallery]) { out.styles = fresh.styles }
            if out.transitions.count >= 10 { out.transitions = fresh.transitions }
        }
        // Wer vor 3.1 alles eingeschaltet hatte, bekommt auch das Neue.
        if (saved["version"] as? Int ?? 0) < 5 {
            if out.styles.isSuperset(of: Set(CollageStyle.allCases).subtracting([.ring, .fan, .line, .book, .float, .spotlight])) { out.styles = fresh.styles }
            if out.transitions.count >= 13 { out.transitions = fresh.transitions }
            if out.effects.count >= 6 { out.effects = fresh.effects }
        }
        if (saved["version"] as? Int ?? 0) < 4 {
            if out.styles.isSuperset(of: Set(CollageStyle.allCases).subtracting([.slices, .ring, .fan, .line, .book, .float, .spotlight])) { out.styles = fresh.styles }
            if out.specials.isSuperset(of: [.compare, .quiz]) { out.specials = fresh.specials }
        }
        if (saved["version"] as? Int ?? 0) < 6 {
            if out.styles.isSuperset(of: Set(CollageStyle.allCases).subtracting([.line, .book, .float, .spotlight])) { out.styles = fresh.styles }
            if out.transitions.count >= 21 { out.transitions = fresh.transitions }
            if out.effects.count >= 9 { out.effects = fresh.effects }
            if out.specials.isSuperset(of: [.compare, .quiz, .years]) { out.specials = fresh.specials }
            // Die Uhr am Fernseher hat jetzt ihren eigenen Platz.
            if out.showClock { out.tvClock = .topRight }
        }
        if (saved["version"] as? Int ?? 0) < 7 {
            if out.transitions.count >= 32 { out.transitions = fresh.transitions }
            if out.effects.count >= 14 { out.effects = fresh.effects }
            if out.atmospheres.count >= 15 { out.atmospheres = fresh.atmospheres }
        }
        out.version = fresh.version
        return out
    }

    static func load() -> ShowSettings { UserDefaults.standard.data(forKey: "settings").map(decode) ?? ShowSettings() }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "settings") }
}

// MARK: Personen und Quellen

struct Person: Identifiable, Hashable {
    let id: String
    var name: String?
    var count: Int
    var keyAsset: PHAsset?
    /// Normiert, Ursprung unten links (Vision-Konvention).
    var keyFace: CGRect
}

enum ShowSource: Codable, Hashable {
    /// `solo`: nur Bilder, auf denen sonst niemand ist.
    case people([String], together: Bool, solo: Bool? = nil)
    case all, favorites, onThisDay
    case album(String), year(Int), topic(Topic), place(String)
    case picked([String])
    case search(String), trip(Date, Date)
    case wish(String)

    /// Eindeutiger Schlüssel, unter dem der Fortschritt gespeichert wird.
    var key: String {
        switch self {
        case .people(let ids, let together, let solo): "people:\(together)\(solo == true ? ":solo" : ""):" + ids.sorted().joined(separator: ",")
        case .all: "all"
        case .favorites: "favorites"
        case .onThisDay: "day:" + Date.now.formatted(.iso8601.year().month().day())
        case .album(let id): "album:" + id
        case .year(let y): "year:\(y)"
        case .topic(let t): "topic:" + t.rawValue
        case .place(let id): "place:" + id
        case .wish(let id): "wish:" + id
        case .search(let text): "search:" + text.lowercased()
        case .trip(let a, let b): "trip:\(Int(a.timeIntervalSince1970))-\(Int(b.timeIntervalSince1970))"
        case .picked(let ids): "picked:\(ids.count):" + (ids.first ?? "")
        }
    }
}

/// Themen, die aus der Bilderkennung entstehen. Die Bezeichner stammen aus Apples Vision-Taxonomie.
enum Topic: String, Codable, Titled {
    case beach, mountains, snow, sunset, party, food, animals, city, flowers, christmas, concert, water
    var id: String { rawValue }
    var title: String {
        switch self {
        case .beach: "Am Meer"
        case .mountains: "In den Bergen"
        case .snow: "Schneetage"
        case .sunset: "Abendhimmel"
        case .party: "Wir feiern"
        case .food: "Genussmomente"
        case .animals: "Tierische Freunde"
        case .city: "In der Stadt"
        case .flowers: "Alles blüht"
        case .christmas: "Weihnachten"
        case .concert: "Bühne frei"
        case .water: "Am Wasser"
        }
    }
    var symbol: String {
        switch self {
        case .beach: "beach.umbrella.fill"
        case .mountains: "mountain.2.fill"
        case .snow: "snowflake"
        case .sunset: "sunset.fill"
        case .party: "birthday.cake.fill"
        case .food: "fork.knife"
        case .animals: "pawprint.fill"
        case .city: "building.2.fill"
        case .flowers: "camera.macro"
        case .christmas: "gift.fill"
        case .concert: "music.mic"
        case .water: "water.waves"
        }
    }
    var labels: Set<String> {
        switch self {
        case .beach: ["beach", "ocean", "shore", "sand"]
        case .mountains: ["mountain", "hill", "cliff", "canyon"]
        case .snow: ["snow", "skiing", "snowboarding", "snowman", "sled"]
        case .sunset: ["sunset_sunrise"]
        case .party: ["celebration", "birthday_cake", "cake", "balloon", "fireworks", "wedding", "candle", "party"]
        case .food: ["food", "meal", "dessert", "pizza", "coffee", "drink"]
        case .animals: ["dog", "cat", "horse", "bird", "animal"]
        case .city: ["cityscape", "skyscraper", "street", "bridge", "castle"]
        case .flowers: ["flower", "blossom", "garden", "rose", "sunflower"]
        case .christmas: ["christmas_tree", "christmas_decoration", "santa_claus"]
        case .concert: ["concert", "stage", "performance"]
        case .water: ["lake", "river", "waterfall", "swimming_pool", "boat"]
        }
    }
}

// MARK: Folien

struct SlideItem: Identifiable {
    let asset: PHAsset
    let image: UIImage
    let focus: CGRect?
    var faces: [CGRect] = []
    var id: String { asset.localIdentifier }
    var aspect: CGFloat { image.size.width / max(image.size.height, 1) }
    /// Das Foto füllt die Fläche nicht, weil sonst ein Gesicht angeschnitten wäre.
    func isShrunk(in size: CGSize) -> Bool { let r = LayoutEngine.frame(aspect: aspect, cell: size, focus: focus, faces: faces).rect; return r.width < size.width - 1 || r.height < size.height - 1 }
}

struct Caption: Equatable { var title: String; var text: String }

struct SlideInfo {
    var title = ""
    var subtitle = ""
    var camera: String?
    var coordinate: CLLocationCoordinate2D?
}

struct PlaceCard {
    let coordinate: CLLocationCoordinate2D
    let name: String
    let date: String
    let seed: UInt64
}

struct ClipPlayback {
    let asset: AVAsset
    let range: CMTimeRange
    let aspect: CGFloat
    /// Live-Fotos laufen in Schleife.
    var loops = false
}

struct TitleCard { let title: String; let subtitle: String; var isOpening = false }

/// Eine Zahl aus der eigenen Geschichte, etwa „1.204 Bilder“.
struct Fact: Equatable, Hashable { let value: Int; let label: String }

struct Quiz: Equatable {
    let question: String
    let options: [String]
    let answer: Int

    /// Drei Jahre zur Auswahl, nie in der Zukunft.
    static func year(_ year: Int, now: Int, using r: inout some RandomNumberGenerator) -> Quiz {
        var years: Set<Int> = [year]
        let near = Array((year - 6)...min(now, year + 6)).filter { $0 != year }.shuffled(using: &r)
        for y in near where years.count < 3 { years.insert(y) }
        let list = years.sorted()
        return Quiz(question: "In welchem Jahr war das?", options: list.map(String.init), answer: list.firstIndex(of: year)!)
    }

    static func month(_ month: Int, using r: inout some RandomNumberGenerator) -> Quiz {
        let names = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"]
        // Nachbarmonate wären nicht zu unterscheiden.
        let far = (1...12).filter { let d = abs($0 - month); return min(d, 12 - d) >= 3 }.shuffled(using: &r)
        let second = far[0], third = far.first { let d = abs($0 - second); return min(d, 12 - d) >= 2 } ?? far[1], list = [month, second, third].sorted()
        return Quiz(question: "In welchem Monat war das?", options: list.map { names[$0 - 1] }, answer: list.firstIndex(of: month)!)
    }

    static func place(_ place: String, others: [String], question: String = "Wo war das?", using r: inout some RandomNumberGenerator) -> Quiz? {
        let wrong = Array(Set(others).subtracting([place])).sorted().shuffled(using: &r).prefix(2)
        guard wrong.count == 2 else { return nil }
        let list = ([place] + wrong).shuffled(using: &r)
        return Quiz(question: question, options: list, answer: list.firstIndex(of: place)!)
    }
}

@MainActor @Observable final class Slide: Identifiable {
    enum Content { case photos(CollageStyle), place(PlaceCard), clip(ClipPlayback), title(TitleCard), quiz(Quiz), compare(String, String), years(String, [String]), puzzle(String), numbers([Fact]) }

    let id = UUID()
    let content: Content
    let items: [SlideItem]
    let seed: UInt64
    let backdrop: UIImage?
    let tone: Tone
    let showsInfo: Bool
    /// Freigestelltes Hauptmotiv für den Tiefeneffekt.
    let cutout: UIImage?
    let assetIDs: [String]
    let date: Date?
    var info: SlideInfo
    var mood: Mood
    var atmosphere: Atmosphere?
    var caption: Caption?
    var miniMap: UIImage?
    /// Bild hinter einer Titelkarte.
    var poster: UIImage?
    var picked: Int?
    /// Gestalt der Folie „Durch die Jahre“.
    var variant = 0
    /// Was auf den gezeigten Bildern erkannt wurde.
    @ObservationIgnored var tags: [String] = []
    var isRevealed = false
    /// Übergang steht fest, die Folie darf vorab aufgebaut werden.
    @ObservationIgnored var isPrepared = false
    /// Werden erst beim Einblenden festgelegt, damit die KI noch mitreden kann.
    var transition = SlideTransition.fade
    var order = 0
    @ObservationIgnored private var layouts: [String: [CGRect]] = [:]

    init(content: Content, items: [SlideItem] = [], backdrop: UIImage? = nil, tone: Tone = Tone(), showsInfo: Bool = true, cutout: UIImage? = nil,
         assetIDs: [String] = [], date: Date? = nil, info: SlideInfo = SlideInfo(), mood: Mood = .calm, atmosphere: Atmosphere? = nil) {
        self.content = content; self.items = items; self.backdrop = backdrop; self.tone = tone; self.showsInfo = showsInfo; self.cutout = cutout
        self.assetIDs = assetIDs; self.date = date; self.info = info; self.mood = mood; self.atmosphere = atmosphere
        seed = .random(in: 0...UInt64.max)
    }

    /// Symbol und Kurztext für die Fernbedienung.
    var label: (symbol: String, text: String) {
        switch content {
        case .photos(let s): (s.symbol, caption?.title ?? info.title)
        case .place(let p): ("globe.europe.africa.fill", p.name)
        case .clip: ("video.fill", info.title)
        case .title(let t): ("textformat", t.title)
        case .quiz(let q): ("questionmark.bubble.fill", q.question)
        case .years(let name, _): ("person.crop.circle.badge.clock", name)
        case .puzzle(let q): ("puzzlepiece.fill", q)
        case .numbers: ("number", "Eure Geschichte in Zahlen")
        case .compare(let a, let b): ("clock.arrow.2.circlepath", "\(a) und \(b)")
        }
    }

    var style: CollageStyle? { if case .photos(let s) = content { s } else { nil } }

    /// So viele Sekunden vorher wird die Folie verdeckt aufgebaut. Karten und Filme brauchen am längsten.
    var lead: Double { switch content { case .place, .clip: 60; default: 6 } }

    func duration(_ standard: Double) -> Double {
        switch content {
        case .photos: standard
        case .place: 11
        case .clip(let c): c.loops ? standard : max(3, c.range.duration.seconds)
        case .title(let t): t.isOpening ? 4.5 : 4
        case .quiz: max(standard, 13)
        case .compare: standard + 2
        case .years: max(standard + 3, Double(items.count) * 2.4 + 4)
        case .puzzle: max(standard + 4, 16)
        case .numbers: max(standard, 11)
        }
    }

    /// - Parameter part: nur diese Bilder, etwa eine Seite im Album.
    func layout(in size: CGSize, gap: CGFloat, margin: CGFloat, part: Range<Int>? = nil) -> [CGRect] {
        let key = "\(Int(size.width))x\(Int(size.height))-\(Int(gap * 10))-\(Int(margin))-\(part?.lowerBound ?? 0)-\(part?.count ?? 0)", items = part.map { Array(self.items[$0]) } ?? self.items
        if let hit = layouts[key] { return hit }
        let rects = LayoutEngine.mosaic(items: items.map { LayoutItem(aspect: $0.aspect, focus: $0.focus) }, in: size, gap: gap, margin: margin, seed: seed)
        layouts[key] = rects
        return rects
    }
}

/// Durchschnittliche Farbstimmung eines Fotos.
struct Tone: Codable, Equatable {
    var red = 0.4, green = 0.35, blue = 0.3
    var brightness: Double { 0.3 * red + 0.59 * green + 0.11 * blue }
    var warmth: Double { red - blue }
    var color: Color { Color(red: red, green: green, blue: blue) }
}
