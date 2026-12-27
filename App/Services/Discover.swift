import Photos
import SwiftUI

/// Findet lohnende Sammlungen: Themen, Orte, Jahre und den heutigen Tag in früheren Jahren.
@MainActor @Observable final class Discover {
    struct Collection: Identifiable, Equatable {
        let source: ShowSource
        var title: String
        var symbol: String
        var count: Int
        var cover: PHAsset?
        var coordinate: CLLocationCoordinate2D?
        var date: Date?
        var id: String { source.key }
        static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.count == b.count && a.title == b.title && a.cover == b.cover }
    }

    struct Numbers: Equatable { var photos = 0, videos = 0, favorites = 0, placeCount = 0, tripCount = 0; var kilometers = 0.0; var first: Date?; var perYear: [Int: Int] = [:]; var perHour: [Int: Int] = [:] }

    private(set) var topics: [Collection] = []
    private(set) var places: [Collection] = []
    private(set) var years: [Collection] = []
    private(set) var trips: [Collection] = []
    private(set) var numbers = Numbers()
    private(set) var today: Collection?
    private(set) var hero: [PHAsset] = []
    private(set) var count = 0
    private(set) var allYears: [Int] = []
    private var lastVeil = -1
    private var naming: Task<Void, Never>?

    nonisolated static func cell(_ l: CLLocation) -> String { "\(Int((l.coordinate.latitude * 4).rounded())),\(Int((l.coordinate.longitude * 3).rounded()))" }

    /// Dieselbe Regel für Anzeige und Wiedergabe.
    nonisolated static func matches(_ a: PHAsset, _ source: ShowSource, _ insights: [String: Insight], now: Date = .now) -> Bool {
        switch source {
        case .all: return true
        case .favorites: return a.isFavorite
        case .year(let y): return a.creationDate.map { Calendar.current.component(.year, from: $0) == y } ?? false
        case .place(let id): return a.location.map { cell($0) == id } ?? false
        case .topic(let t): return insights[a.localIdentifier].map { !t.labels.isDisjoint(with: $0.tags) } ?? false
        case .trip(let start, let end): return a.creationDate.map { $0 >= start && $0 <= end } ?? false
        case .onThisDay: return a.creationDate.map { isAnniversary($0, now: now) } ?? false
        default: return false
        }
    }

    /// Gleicher Kalendertag, ein Tag Spielraum, aber aus einem früheren Jahr.
    nonisolated static func isAnniversary(_ date: Date, now: Date) -> Bool {
        let c = Calendar.current
        let years = c.component(.year, from: now) - c.component(.year, from: date)
        guard years > 0, let moved = c.date(byAdding: .year, value: years, to: date) else { return false }
        return abs(c.dateComponents([.day], from: c.startOfDay(for: moved), to: c.startOfDay(for: now)).day ?? 99) <= 1
    }

    private static func trip(_ place: String, _ date: Date?) -> String {
        [place.components(separatedBy: ",")[0], date?.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "de_DE")))].compactMap { $0 }.joined(separator: ", ")
    }

    /// Jeden Tag eine andere Sammlung ganz oben.
    var highlight: Collection? {
        if let today { return today }
        let list = (trips + topics + places).filter { !$0.title.isEmpty && $0.count >= 6 }
        return list.isEmpty ? nil : list[(Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0) % list.count]
    }

    func refresh(_ insights: [String: Insight], veil: Veil, revision: Int, faces: [String: Int]) async {
        struct Found: @unchecked Sendable { var topics: [Collection] = []; var places: [Collection] = []; var years: [Collection] = []; var trips: [Collection] = []; var numbers = Numbers(); var today: Collection?; var hero: [PHAsset] = []; var count = 0 }
        let found = await Task.detached { () -> Found in
            let all = await PhotoLibrary.everything().filter { a in veil.allows(a.localIdentifier, faces: a.mediaType == .video ? faces[a.localIdentifier] : insights[a.localIdentifier]?.faces) }
            var f = Found(); f.count = all.count
            func best(_ list: [PHAsset]) -> PHAsset? {
                list.filter { $0.mediaType == .image }.max { score($0) < score($1) } ?? list.first
            }
            func score(_ a: PHAsset) -> Float { let i = insights[a.localIdentifier]; return (i?.score ?? 0) + (a.isFavorite ? 0.7 : 0) - (i?.isDocument == true ? 2 : 0) }
            var byYear: [Int: [PHAsset]] = [:], byCell: [String: [PHAsset]] = [:], byTopic: [Topic: [PHAsset]] = [:], today: [PHAsset] = []
            for a in all {
                if let d = a.creationDate {
                    byYear[Calendar.current.component(.year, from: d), default: []].append(a)
                    if Discover.isAnniversary(d, now: .now) { today.append(a) }
                }
                if let l = a.location { byCell[Discover.cell(l), default: []].append(a) }
                if let tags = insights[a.localIdentifier]?.tags, !tags.isEmpty { for t in Topic.allCases where !t.labels.isDisjoint(with: tags) { byTopic[t, default: []].append(a) } }
            }
            let located = all.filter { $0.location != nil && $0.creationDate != nil }
            let trips = Trips.find(located.map { Trips.Shot(date: $0.creationDate!, latitude: $0.location!.coordinate.latitude, longitude: $0.location!.coordinate.longitude) })
            f.trips = trips.reversed().map { t in
                let part = Array(located[t.range])
                return Collection(source: .trip(t.start, t.end), title: "", symbol: "airplane", count: part.count, cover: best(part), coordinate: located[t.middle].location?.coordinate, date: t.start)
            }
            f.numbers = Numbers(photos: all.count { $0.mediaType == .image }, videos: all.count { $0.mediaType == .video }, favorites: all.count(where: \.isFavorite), placeCount: byCell.count, tripCount: trips.count, kilometers: trips.map(\.kilometers).max() ?? 0,
                                first: all.compactMap(\.creationDate).min(), perYear: byYear.mapValues(\.count), perHour: Dictionary(grouping: all.compactMap(\.creationDate)) { Calendar.current.component(.hour, from: $0) }.mapValues(\.count))
            f.years = byYear.sorted { $0.key > $1.key }.map { Collection(source: .year($0.key), title: String($0.key), symbol: "calendar", count: $0.value.count, cover: best($0.value)) }
            f.places = byCell.filter { $0.value.count >= 5 }.sorted { $0.value.count > $1.value.count }.prefix(30).map {
                let cover = best($0.value)
                return Collection(source: .place($0.key), title: "", symbol: "mappin.and.ellipse", count: $0.value.count, cover: cover, coordinate: (cover?.location ?? $0.value[0].location)?.coordinate)
            }
            f.topics = Topic.allCases.compactMap { t in byTopic[t].flatMap { $0.count >= 4 ? Collection(source: .topic(t), title: t.title, symbol: t.symbol, count: $0.count, cover: best($0)) : nil } }.sorted { $0.count > $1.count }
            if today.count >= 2 { f.today = Collection(source: .onThisDay, title: "An diesem Tag", symbol: "calendar.badge.clock", count: today.count, cover: best(today)) }
            let photos = all.filter { $0.mediaType == .image }
            let loved = photos.filter { $0.isFavorite || (insights[$0.localIdentifier]?.score ?? -1) > 0.5 }
            f.hero = Array((loved.isEmpty ? photos : loved).shuffled().prefix(12))
            return f
        }.value
        let titles = Dictionary(places.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        withAnimation(.smooth) {
            topics = found.topics; years = found.years; today = found.today; count = found.count; numbers = found.numbers
            trips = found.trips.map { var t = $0; t.title = t.coordinate.flatMap { Places.shared.known($0) }.map { Self.trip($0, t.date) } ?? ""; return t }
            allYears = found.years.compactMap { if case .year(let y) = $0.source { y } else { nil } }
            places = found.places.map { var p = $0; p.title = titles[p.id].flatMap { $0.isEmpty ? nil : $0 } ?? p.coordinate.flatMap { Places.shared.known($0) } ?? ""; return p }
            if hero.isEmpty || lastVeil != revision { hero = found.hero; lastVeil = revision }
        }
        naming?.cancel()
        naming = Task {
            for t in trips where t.title.isEmpty {
                guard !Task.isCancelled, let c = t.coordinate else { continue }
                if let name = await Places.shared.name(CLLocation(latitude: c.latitude, longitude: c.longitude), wait: 8), let i = trips.firstIndex(where: { $0.id == t.id }) { trips[i].title = Self.trip(name, t.date) }
                try? await Task.sleep(for: .milliseconds(400))
            }
            for p in places where p.title.isEmpty {
                guard !Task.isCancelled, let c = p.coordinate else { continue }
                if let name = await Places.shared.name(CLLocation(latitude: c.latitude, longitude: c.longitude), wait: 8), let i = places.firstIndex(where: { $0.id == p.id }) { places[i].title = name }
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
    }
}
