import SwiftUI
import Vision
import XCTest
@testable import SchoeneMomente

final class UpdateTests: XCTestCase {
    func testOldSettingsSurviveUpdate() {
        let s = ShowSettings.decode(Data(#"{"duration":25,"photosPerCollage":4,"styles":["hero"],"music":"gibtesnicht","altesFeld":1}"#.utf8))
        XCTAssertEqual(s.duration, 25); XCTAssertEqual(s.photosPerCollage, 4); XCTAssertEqual(s.styles, [.hero])
        XCTAssertEqual(s.music, .auto, "Ungültiges fällt auf den Standard zurück")
        XCTAssertEqual(s.videos, .normal)
    }

    func testCaptionsSoundLikeMemories() {
        for bad in ["Zwei Personen am Tisch", "2 Personen mit Kuchen", "Ein Mann und eine Frau", "Das Foto zeigt einen See", "Eine Frau lacht"] {
            XCTAssertFalse(CaptionPrompt.isLovely(Caption(title: bad, text: "")), bad)
        }
        for good in ["Ihr beide ganz oben", "Wind im Haar", "Euer Abend am Meer"] { XCTAssertTrue(CaptionPrompt.isLovely(Caption(title: good, text: "")), good) }
    }

    func testNamesOnlyWhenWanted() {
        var f = CaptionPrompt.Facts(); f.names = ["Testname"]; f.faces = 1
        XCTAssertTrue(CaptionPrompt.text(f, voice: .names).contains("Testname"))
        XCTAssertFalse(CaptionPrompt.text(f, voice: .you).contains("Testname"))
    }

    func testCaptionParsing() {
        let r = CaptionPrompt.parse("**TITEL:** \"Am Meer\"\nSATZ: Wind im Haar.\nSTIMMUNG: fröhlich")
        XCTAssertEqual(r?.0, Caption(title: "Am Meer", text: "Wind im Haar.")); XCTAssertEqual(r?.1, .joyful)
        XCTAssertNil(CaptionPrompt.parse("irgendwas"))
    }

    @MainActor func testSessionIsStoredAndResumes() async {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let store = SessionStore(url: url)
        var s = ShowSession(source: .topic(.beach), title: "Am Meer"); s.total = 10
        s.markSeen(["a", "b", "aussortiert"], showing: ["a", "b"])
        store.update(s); store.block(["x"])
        await store.save()
        let again = SessionStore(url: url)
        XCTAssertEqual(again.session(for: .topic(.beach))?.last, ["a", "b"])
        XCTAssertEqual(again.session(for: .topic(.beach))?.seen.count, 3)
        XCTAssertEqual(again.blocked, ["x"])
        s.restart(); XCTAssertTrue(s.seen.isEmpty)
    }

    func testIndexSurvivesBrokenLastLine() throws {
        let log = LineLog<Insight>(url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        try log.append([Insight(id: "1", score: 0.5, focus: CGRect(x: 0, y: 0, width: 1, height: 1), tags: ["beach"]), Insight(id: "2")])
        let h = try FileHandle(forWritingTo: log.url); try h.seekToEnd(); try h.write(contentsOf: Data(#"{"id":"kap"#.utf8)); try h.close()
        try log.append([Insight(id: "3")])
        XCTAssertEqual(log.load().map(\.id), ["1", "2", "3"])
        XCTAssertEqual(log.load()[0].tags, ["beach"])
    }

    func testEveryMoodHasTransitionsAndMusic() {
        for m in Mood.allCases { XCTAssertFalse(SlideTransition.matching(m).isEmpty); XCTAssertFalse(PhotoEffect.matching(m).isEmpty); XCTAssertFalse(Track.matching(m).isEmpty) }
        XCTAssertEqual(Director.pick([SlideTransition.flip], preferring: [.fade], avoiding: [.flip]), .flip, "Auch mit nur einem erlaubten Übergang geht es weiter")
    }

    func testClipsStayShort() {
        XCTAssertEqual(VideoClip.trimmed(start: 5, length: 40, limit: 8, videoLength: 60)?.length, 8)
        XCTAssertNil(VideoClip.trimmed(start: 59, length: 8, limit: 8, videoLength: 60))
        XCTAssertEqual(VideoClip.around(7.9, limit: 8, videoLength: 8), VideoClip(start: 0, length: 8))
        XCTAssertEqual(VideoClip.around(58, limit: 8, videoLength: 60), VideoClip(start: 52, length: 8))
        let part = VideoClip.split(VideoClip.faceID(video: "AB/L0/001", index: 2))
        XCTAssertEqual(part.asset, "AB/L0/001"); XCTAssertEqual(part.clip, 2)
    }

    func testAnniversary() {
        let c = Calendar.current, now = c.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 9))!
        XCTAssertTrue(Discover.isAnniversary(c.date(from: DateComponents(year: 2020, month: 6, day: 14, hour: 23))!, now: now))
        XCTAssertFalse(Discover.isAnniversary(c.date(from: DateComponents(year: 2020, month: 6, day: 18))!, now: now))
        XCTAssertFalse(Discover.isAnniversary(now, now: now))
    }

    func testRemainingTime() {
        var p = Pace(); let t = Date.now
        p.add(0, at: t); p.add(100, at: t.addingTimeInterval(60))
        XCTAssertEqual(p.remaining(1000), "noch etwa 10 Min.")
    }

    func testTopicLabelsExist() throws {
        let known = Set(try VNClassifyImageRequest().supportedIdentifiers())
        let dead = Topic.allCases.filter { known.isDisjoint(with: $0.labels) }
        let unknown = Topic.allCases.flatMap(\.labels).filter { !known.contains($0) }.sorted()
        print("Unbekannte Bezeichner: \(unknown)")
        XCTAssertTrue(dead.isEmpty, "\(dead)")
    }

    private let library = (people: [(id: "p1", name: "Testperson")], places: [(id: "c1", name: "Barcelona, Spanien"), (id: "c2", name: "Sevilla, Spanien")])
    private func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date { Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }

    func testSearchUnderstandsGerman() {
        let now = day(2026, 5, 10)
        let f = SearchParser.parse("Strand mit Testperson im Sommer 2021 in Barcelona", people: library.people, places: library.places, now: now)
        XCTAssertEqual(f.people, ["p1"]); XCTAssertEqual(f.places, ["c1"]); XCTAssertEqual(f.years, [2021]); XCTAssertEqual(f.months, [6, 7, 8]); XCTAssertEqual(f.labels.count, 1); XCTAssertTrue(f.unknown.isEmpty)
        XCTAssertEqual(SearchParser.parse("Spanien", people: [], places: library.places).places, ["c1", "c2"])
        XCTAssertEqual(SearchParser.parse("letztes Jahr", people: [], places: [], now: now).years, [2025])
        let summer = SearchParser.parse("letzten Sommer", people: [], places: [], now: now); XCTAssertEqual(summer.years, [2025]); XCTAssertEqual(summer.months, [6, 7, 8])
        XCTAssertEqual(SearchParser.parse("2018 bis 2020", people: [], places: []).years, [2018, 2019, 2020])
        XCTAssertEqual(SearchParser.parse("Hunde", people: [], places: []).labels, [["dog"]])
        XCTAssertEqual(SearchParser.parse("Xylofix", people: [], places: []).unknown, ["xylofix"])
        XCTAssertTrue(SearchParser.parse("Videos", people: [], places: []).onlyVideos)
    }

    func testSearchFilters() {
        let f = SearchParser.parse("Kuchen März", people: [], places: [])
        XCTAssertTrue(f.matches(.init(date: day(2020, 3, 2), tags: ["cake"])))
        XCTAssertFalse(f.matches(.init(date: day(2020, 4, 2), tags: ["cake"]))); XCTAssertFalse(f.matches(.init(date: day(2020, 3, 2), tags: ["dog"])))
        XCTAssertTrue(SearchParser.parse("Weihnachten", people: [], places: []).matches(.init(date: day(2019, 12, 24))))
    }

    func testSearchWordsExistInVision() throws {
        let known = Set(try VNClassifyImageRequest().supportedIdentifiers())
        print("Unbekannte Suchmotive: \(Set(SearchParser.words.values.flatMap { $0 }).subtracting(known).sorted())")
        let dead = SearchParser.words.filter { known.isDisjoint(with: $0.value) }.keys.sorted()
        print("Unbekannte Suchwörter: \(dead)")
        XCTAssertLessThan(dead.count, 25)
    }

    func testTripsAreFoundAwayFromHome() {
        var shots = (0..<40).map { Trips.Shot(date: day(2021, 1, 1).addingTimeInterval(Double($0) * 86400), latitude: 48.1, longitude: 11.6) }
        shots += (0..<12).map { Trips.Shot(date: day(2021, 6, 1).addingTimeInterval(Double($0) * 6 * 3600), latitude: 41.4, longitude: 2.2) }
        shots.append(.init(date: day(2021, 6, 20), latitude: 48.1, longitude: 11.6))
        let trips = Trips.find(shots)
        XCTAssertEqual(trips.count, 1); XCTAssertEqual(trips.first?.range, 40...51); XCTAssertEqual(trips.first?.kilometers ?? 0, 1050, accuracy: 80)
    }

    func testQuizIsFair() {
        var r = SeededRandom(1)
        for y in 2000...2026 { let q = Quiz.year(y, now: 2026, using: &r); XCTAssertEqual(q.options.count, 3); XCTAssertEqual(q.options[q.answer], String(y)); XCTAssertEqual(Set(q.options).count, 3); XCTAssertFalse(q.options.contains { Int($0)! > 2026 }) }
        XCTAssertNil(Quiz.place("Rom", others: ["Rom", "Paris"], using: &r)); XCTAssertEqual(Quiz.place("Rom", others: ["Paris", "Wien"], using: &r).map { $0.options[$0.answer] }, "Rom")
    }

    func testProgramsKeepOwnSettings() {
        var mine = ShowSettings(); mine.ai = .gemma; mine.voice = .you
        for p in Program.allCases { let s = p.applied(to: mine); XCTAssertEqual(s.ai, .gemma); XCTAssertEqual(s.voice, .you); XCTAssertFalse(s.styles.isEmpty); XCTAssertFalse(s.transitions.isEmpty) }
    }

    func testNewStylesArriveForOldUsers() {
        let old = #"{"styles":["mosaic","hero","prints","editorial","film","gallery"],"transitions":["fade"]}"#
        let s = ShowSettings.decode(Data(old.utf8)); XCTAssertEqual(s.styles, Set(CollageStyle.allCases)); XCTAssertEqual(s.transitions, [.fade])
    }

    func testRemindersOnlyOnRealAnniversaries() {
        let plan = Reminders.plan([day(2020, 6, 16), day(2021, 6, 16), day(2022, 6, 16), day(2020, 6, 17)], now: day(2026, 6, 15), days: 5)
        XCTAssertEqual(plan.count, 1); XCTAssertEqual(plan.first?.count, 3); XCTAssertEqual(plan.first?.years, 6)
    }

    @MainActor func testUpcomingIsPreparedOnce() {
        XCTAssertEqual(Slide(content: .title(TitleCard(title: "a", subtitle: ""))).duration(20), 4)
        XCTAssertTrue(Evening.auto.isOn(hour: 22)); XCTAssertFalse(Evening.auto.isOn(hour: 12))
    }

    /// Nach jedem Übergang muss der ganze Bildschirm bedeckt sein, auch in den Ecken.
    @MainActor func testTransitionsEndFullyCovered() throws {
        for size in [CGSize(width: 90, height: 196), CGSize(width: 192, height: 108)] {
            for kind in SlideTransition.allCases {
                for p in [0.991, 0.999, 1.0] where p > 0.995 || [.honeycomb, .brush, .ink, .shutter, .snowfall, .burst, .spiral, .wave, .ripple, .blossom, .keys].contains(kind) {
                    let r = ImageRenderer(content: ZStack { Color.black; Color.white.modifier(Reveal(p: p, kind: kind)) }.frame(width: size.width, height: size.height))
                    r.scale = 1
                    let cg = try XCTUnwrap(r.cgImage), w = cg.width, h = cg.height
                    var pixels = [UInt8](repeating: 0, count: w * h)
                    let c = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
                    c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                    var darkest: UInt8 = 255
                    for y in 3..<(h - 3) { for x in 3..<(w - 3) { darkest = min(darkest, pixels[y * w + x]) } }
                    XCTAssertGreaterThan(darkest, 215, "\(kind) bei \(p), \(size)")
                }
            }
        }
    }

    func testUnknownPeopleBecomePlaceholders() {
        func parse(_ t: String, _ relations: [String: [String]] = [:], names: [String] = []) -> SearchFilter { SearchParser.parse(t, people: [("1", "Anna"), ("2", "Ben Muster"), ("3", "Ben Beispiel")], places: [("x", "Barcelona, Spanien")], me: ("9", "Ich"), relations: relations, names: names) }
        let open = parse("Ich und meine Mama am Strand")
        XCTAssertEqual(open.slots.map(\.key), ["mama"]); XCTAssertEqual(open.people, ["9"]); XCTAssertEqual(open.scene, "Strand"); XCTAssertEqual(open.slots[0].question, "Wer ist deine Mama?")
        let known = parse("Ich und meine Mama am Strand", ["mama": ["7"]])
        XCTAssertTrue(known.slots.isEmpty); XCTAssertEqual(Set(known.people), ["9", "7"])
        XCTAssertEqual(parse("Papas Geburtstag").slots.map(\.key), ["papa"]); XCTAssertEqual(parse("Urlaub ohne meinen Bruder").slots.first?.isExcluded, true)
        XCTAssertTrue(parse("Eine Mutter mit Kind").slots.isEmpty, "Das beschreibt ein Bild, nicht die eigene Mutter"); XCTAssertTrue(parse("Abendessen mit Freunden").slots.isEmpty)
        XCTAssertEqual(parse("Meine Familie an Weihnachten", ["familie": ["1", "4"]]).anyOf, [["1", "4"]])
        XCTAssertEqual(parse("Anna und Mia", names: ["Anna", "Mia"]).slots.map(\.key), ["name:mia"])
        XCTAssertEqual(parse("Ben im Sommer").slots.first?.among.sorted(), ["2", "3"], "Zwei heißen Ben, also wird gefragt"); XCTAssertEqual(parse("Ben Muster im Sommer").people, ["2"])
        XCTAssertEqual(parse("Ben im Sommer", ["name:ben": ["3"]]).people, ["3"])
    }

    func testDescriptionsSteerTheShow() {
        func parse(_ t: String) -> SearchFilter { SearchParser.parse(t, people: [("1", "Anna")], places: [], now: day(2026, 6, 15)) }
        let calm = parse("Anna am Strand, ganz ruhig, eine halbe Stunde")
        XCTAssertEqual(calm.program, .fireside); XCTAssertEqual(calm.minutes, 30); XCTAssertEqual(calm.scene, "Strand"); XCTAssertEqual(calm.people, ["1"])
        XCTAssertEqual(parse("vor drei Jahren").years, [2023]); XCTAssertEqual(parse("Anna vor 5 Jahren").years, [2021]); XCTAssertEqual(parse("90er").years, Set(1990...1999))
        XCTAssertTrue(parse("letzte Woche").matches(.init(date: day(2026, 6, 6)))); XCTAssertFalse(parse("letzte Woche").matches(.init(date: day(2026, 5, 1))))
        XCTAssertFalse(parse("Strand ohne Hund").matches(.init(tags: ["beach", "dog"]))); XCTAssertTrue(parse("Strand ohne Hund").matches(.init(tags: ["beach"])))
        XCTAssertEqual(parse("Anna ohne Brille").withoutScenes, ["brille"]); XCTAssertTrue(parse("Nur wir zwei").isPrivate)
        XCTAssertEqual(parse("Strand ohne Menschen").wantsFaces, false)
    }

    func testVagueDescriptionsAskBack() {
        let library = FollowUp.Library(people: ["Anna"], years: [2025, 2024], places: ["Barcelona"], topics: [.beach])
        func ask(_ t: String, _ n: Int) -> [FollowUp] { FollowUp.next(for: SearchParser.parse(t, people: [("1", "Anna")], places: []), count: n, in: library) }
        XCTAssertEqual(ask("Schöne Momente", 0).map(\.id), ["wer", "wann", "was"]); XCTAssertEqual(ask("Anna", 500).map(\.id), ["wann", "was", "wo"]); XCTAssertTrue(ask("Anna am Strand 2025", 12).isEmpty)
        // Jede Antwort muss die Suche auch wirklich weiterbringen.
        for q in ask("Schöne Momente", 0) { for a in q.answers {
            let f = SearchParser.parse(FollowUp.add(a, to: "Schöne Momente"), people: [("1", "Anna")], places: []); XCTAssertFalse(f.isEmpty, a.text); XCTAssertTrue(f.unknown.isEmpty, "\(a.text): \(f.unknown)")
        } }
    }

    func testIdeasInventNothing() {
        XCTAssertTrue(Muse.isHonest("Annas Sommer", for: "Anna im Sommer")); XCTAssertTrue(Muse.isHonest("Momente mit Anna am Strand", for: "Anna am Strand"))
        XCTAssertFalse(Muse.isHonest("Annas Hochzeit", for: "Anna im Sommer")); XCTAssertFalse(Muse.isHonest("Sommer 2019", for: "Sommer 2020"))
        for (text, _) in Muse.drafts(people: ["Anna", "Ben"], places: ["Rom"], years: [2024], topics: [.beach, .snow]) {
            let f = SearchParser.parse(text, people: [("1", "Anna"), ("2", "Ben")], places: [("r", "Rom, Italien")]); XCTAssertFalse(f.isEmpty, text); XCTAssertTrue(f.slots.isEmpty && f.unknown.isEmpty, text)
        }
    }

    func testOnlyRealPhotosCount() {
        func kind(_ name: String, special: Bool = false, video: Bool = false, _ w: Int = 4032, _ h: Int = 3024, place: Bool = false, make: String? = nil) -> PhotoOrigin { .guess(.init(name: name, isSpecial: special, isVideo: video, width: w, height: h, hasPlace: place, make: make)) }
        XCTAssertEqual(kind("IMG_1234.HEIC"), .iphone); XCTAssertEqual(kind("IMG_1234.JPG", make: "Apple"), .iphone); XCTAssertEqual(kind("x.jpg", special: true), .iphone)
        XCTAssertEqual(kind("DSC01234.JPG"), .camera); XCTAssertEqual(kind("IMG_9999.JPG", make: "Canon"), .camera); XCTAssertEqual(kind("IMG_1234.JPG", place: true), .camera)
        XCTAssertEqual(kind("IMG_1234.JPG", 1200, 1600, make: ""), .other, "Aus WhatsApp gespeichert"); XCTAssertEqual(kind("IMG-20230101-WA0001.jpg"), .other); XCTAssertEqual(kind("IMG_1234.JPG"), .unsure)
        XCTAssertEqual(kind("IMG_1234.PNG", 1206, 2622), .screen); XCTAssertEqual(kind("IMG_1234.JPG", 1206, 2622, make: ""), .screen); XCTAssertEqual(kind("RPReplay_Final123.mp4", video: true), .screen); XCTAssertEqual(kind("IMG_1234.JPG", 1206, 2622, make: "Apple"), .iphone)
        XCTAssertTrue(PhotoOrigin.other.fits(.all)); XCTAssertFalse(PhotoOrigin.screen.fits(.all)); XCTAssertFalse(PhotoOrigin.unsure.fits(.camera)); XCTAssertFalse(PhotoOrigin.camera.fits(.iphone))
        var v = Veil(); v.screens = ["s"]; XCTAssertFalse(v.allows("s", faces: nil)); XCTAssertTrue(v.allows("a", faces: nil))
        v.real = ["a"]; XCTAssertTrue(v.allows("a", faces: nil)); XCTAssertFalse(v.allows("b", faces: nil))
    }

    func testTwinsAndRepeatsAreLeftOut() {
        let start = day(2024, 5, 1), v: [String: [Float]] = ["a": [1, 0, 0], "b": [0.99, 0.1, 0], "c": [0, 1, 0], "d": [0.95, 0.25, 0]]
        func shot(_ id: String, _ after: Double, _ score: Float) -> Likeness.Shot { .init(id: id, date: start.addingTimeInterval(after), score: score) }
        XCTAssertEqual(Likeness.doubles([shot("a", 0, 0.2), shot("b", 30, 0.9), shot("c", 60, 0.1)]) { v[$0] }, ["a"], "Das schönere bleibt")
        XCTAssertEqual(Likeness.doubles([shot("a", 0, 0.2), shot("b", 4000, 0.9)]) { v[$0] }, [], "Stunden später ist es ein neuer Moment")
        XCTAssertEqual(Likeness.doubles([shot("x", 0, 0.5), shot("y", 1, 0.2)]) { _ in nil }, ["y"], "Serienbild auch ohne Beschreibung")
        XCTAssertTrue(Likeness.isTwin(v["a"]!, v["b"]!, apart: .infinity)); XCTAssertFalse(Likeness.isTwin(v["a"]!, v["d"]!, apart: .infinity)); XCTAssertEqual(Likeness.cosine([0, 0], [0, 0]), 0)
        var spent = Spent(); spent.add(["a"], now: start); XCTAssertFalse(spent.isFresh("a", now: start.addingTimeInterval(86400 * 30))); XCTAssertTrue(spent.isFresh("a", now: start.addingTimeInterval(86400 * 46))); XCTAssertTrue(spent.isFresh("b", now: start))
        var r = SeededRandom(4), seen: Set<[Int]> = []
        for _ in 0..<20 { let p = YearPicker.pick(Array(2008...2025), count: 6, using: &r); XCTAssertEqual(p.count, 6); XCTAssertEqual(p, Array(Set(p)).sorted()); seen.insert(p) }
        XCTAssertGreaterThan(seen.count, 15, "Jedes Mal eine andere Auswahl"); XCTAssertEqual(YearPicker.pick([2020, 2021], count: 6, using: &r), [2020, 2021])
        XCTAssertGreaterThanOrEqual(Special.years.distance, 50)
        var old = ShowSettings(); old.version = 6; old.transitions = Set(SlideTransition.allCases.prefix(32)); old.atmospheres = Set(Atmosphere.allCases.prefix(15)); old.effects = Set(PhotoEffect.allCases.prefix(14))
        let s = ShowSettings.decode(try! JSONEncoder().encode(old)); XCTAssertEqual(s.transitions, Set(SlideTransition.allCases)); XCTAssertEqual(s.atmospheres, Set(Atmosphere.allCases)); XCTAssertEqual(s.effects, Set(PhotoEffect.allCases))
    }

    func testVersionFiveBringsNewThings() {
        var old = ShowSettings(); old.version = 5; old.showClock = true
        old.styles = Set(CollageStyle.allCases).subtracting([.line, .book, .float, .spotlight]); old.transitions = Set(SlideTransition.allCases.prefix(21)); old.effects = Set(PhotoEffect.allCases.prefix(9)); old.specials = [.compare, .quiz, .years]
        let s = ShowSettings.decode(try! JSONEncoder().encode(old))
        XCTAssertEqual(s.styles, Set(CollageStyle.allCases)); XCTAssertEqual(s.transitions, Set(SlideTransition.allCases)); XCTAssertEqual(s.effects, Set(PhotoEffect.allCases)); XCTAssertEqual(s.specials, Set(Special.allCases)); XCTAssertEqual(s.tvClock, .topRight)
        old.styles = [.hero]; XCTAssertEqual(ShowSettings.decode(try! JSONEncoder().encode(old)).styles, [.hero], "Eine eigene Auswahl bleibt")
        var r = SeededRandom(2); for m in 1...12 { let q = Quiz.month(m, using: &r); XCTAssertEqual(Set(q.options).count, 3) }
        for a in 0..<Program.acts.count { XCTAssertFalse(Program.grand.applied(to: ShowSettings(), act: a).styles.isEmpty) }
        for x in stride(from: 0.02, through: 1, by: 0.02) { XCTAssertTrue((0...0.61).contains(GlassLook.shade(x) ?? 0)) }
    }

    func testCaptionsOnlyNameWhatIsThere() {
        func ok(_ t: String, _ tags: [String], _ place: String? = nil) -> Bool { CaptionPrompt.isGrounded(Caption(title: t, text: ""), tags: tags, place: place) }
        for t in ["Ihr und der Kuchen", "Geburtstagskuchen für euch", "Kuchenduft", "Euer Hund am Strand", "Kerzenschein", "Schnee"] { XCTAssertFalse(ok(t, ["sky", "outdoor"]), t) }
        XCTAssertTrue(ok("Ihr und der Kuchen", ["cake"])); XCTAssertTrue(ok("Abend am Meer", ["ocean"])); XCTAssertTrue(ok("Endlich zu Hause", []))
        XCTAssertTrue(ok("Sommer in Schloss Holte", [], "Schloss Holte, Deutschland")); XCTAssertTrue(ok("Ihr zwei im Juni", []))
        // Die Anweisung selbst darf der KI keine Motive in den Mund legen.
        for v in CaptionVoice.allCases { for tone in CaptionTone.allCases {
            let r = CaptionPrompt.rules(voice: v, tone: tone).lowercased()
            for w in ["kuchen", "torte", "pulli", "hund", "strand"] { XCTAssertFalse(r.contains(w), w) }
        } }
    }

    func testHiddenPeopleNeverPass() {
        var v = Veil(isActive: true, blocked: ["a"], known: ["a": 2, "b": 1, "c": 1], needsCheck: true)
        XCTAssertFalse(v.allows("a", faces: 2)); XCTAssertTrue(v.allows("b", faces: 1))
        XCTAssertFalse(v.allows("neu", faces: nil), "Ungeprüftes ist nicht sicher"); XCTAssertFalse(v.allows("fremd", faces: 1)); XCTAssertTrue(v.allows("landschaft", faces: 0))
        XCTAssertTrue(v.allows("c", faces: 3)); v.isStrict = true; XCTAssertFalse(v.allows("c", faces: 3))
        XCTAssertTrue(Veil().allows("a", faces: nil))
    }

    func testSearchWithout() {
        let f = SearchParser.parse("Anna ohne Ben am Strand", people: [("a", "Anna"), ("b", "Ben")], places: [])
        XCTAssertEqual(f.people, ["a"]); XCTAssertEqual(f.without, ["b"]); XCTAssertTrue(f.unknown.isEmpty)
    }

    func testOldSessionsStillLoad() throws {
        let old = Data(#"{"people":{"_0":["x"],"together":true}}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(ShowSource.self, from: old), .people(["x"], together: true))
        XCTAssertNotEqual(ShowSource.people(["x"], together: false, solo: true).key, ShowSource.people(["x"], together: false).key)
    }

    func testVersionThreeGetsNewStyles() {
        var s = ShowSettings(); s.version = 3; s.styles.remove(.slices); s.specials = [.compare, .quiz]
        let n = ShowSettings.decode(try! JSONEncoder().encode(s)); XCTAssertTrue(n.styles.contains(.slices)); XCTAssertTrue(n.specials.contains(.years))
        s.version = 4; XCTAssertFalse(ShowSettings.decode(try! JSONEncoder().encode(s)).styles.contains(.slices))
    }

    func testFacesAreNeverCut() {
        var r = SeededRandom(11)
        func n(_ a: CGFloat, _ b: CGFloat) -> CGFloat { CGFloat.random(in: a...b, using: &r) }
        for _ in 0..<3000 {
            let aspect = n(0.45, 2.2), cell = CGSize(width: n(100, 1900), height: n(100, 1100))
            let faces = (0..<Int.random(in: 1...5, using: &r)).map { _ in let h = n(0.05, 0.4), w = min(0.5, h * 0.8 / aspect); return CGRect(x: n(0, 1 - w), y: n(0, 1 - h), width: w, height: h) }
            let all = faces.dropFirst().reduce(faces[0]) { $0.union($1) }, (f, zoom) = LayoutEngine.frame(aspect: aspect, cell: cell, focus: all, faces: faces)
            let window = CGRect(origin: .zero, size: cell), c = CGPoint(x: f.minX + all.midX * f.width, y: f.minY + all.midY * f.height)
            XCTAssertEqual(f.width / f.height, aspect, accuracy: 0.01)
            for z in [1, min(zoom, 1.15)] { for b in faces {
                let p = CGRect(x: c.x + (f.minX + b.minX * f.width - c.x) * z, y: c.y + (f.minY + b.minY * f.height - c.y) * z, width: b.width * f.width * z, height: b.height * f.height * z)
                let seen = p.intersection(window), part = seen.isNull ? 0 : seen.width * seen.height / (p.width * p.height)
                XCTAssertTrue(part > 0.98 || part < 0.05 || z > 1 && part < 0.2, "Gesicht zu \(Int(part * 100)) % sichtbar, Zoom \(z)")
            } }
        }
        XCTAssertEqual(LayoutEngine.frame(aspect: 1.5, cell: CGSize(width: 300, height: 200), focus: nil, faces: []).rect.width, 300, accuracy: 1)
    }

    func testWordPiecesMatchTraining() throws {
        let raw = try String(contentsOf: XCTUnwrap(Bundle.main.url(forResource: "clip-woerter", withExtension: "txt")), encoding: .utf8), p = WordPieces(words: raw.components(separatedBy: "\n"))
        XCTAssertEqual(p.encode("Motorroller"), [2, 7271, 26633, 297, 3])
        XCTAssertEqual(p.encode("ein Foto von Mädchen am Strand, Größe"), [2, 445, 33645, 334, 21215, 525, 17984, 17, 22212, 3])
        XCTAssertEqual(p.encode("Straßenbahn-Haltestelle"), [2, 30596, 6767, 18, 8877, 23123, 3313, 3])
    }

    func testPicturesMatchGermanWords() async throws {
        func art(_ draw: @escaping (CGContext) -> Void) -> CGImage { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return UIGraphicsImageRenderer(size: CGSize(width: 640, height: 480), format: f).image { UIColor.white.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 640, height: 480)); draw($0.cgContext) }.cgImage! }
        let circle = art { $0.setFillColor(UIColor(red: 0.86, green: 0.08, blue: 0.08, alpha: 1).cgColor); $0.fillEllipse(in: CGRect(x: 170, y: 90, width: 300, height: 300)) }
        let meadow = art { $0.setFillColor(UIColor(red: 0.35, green: 0.63, blue: 0.94, alpha: 1).cgColor); $0.fill(CGRect(x: 0, y: 0, width: 640, height: 240)); $0.setFillColor(UIColor(red: 0.16, green: 0.59, blue: 0.16, alpha: 1).cgColor); $0.fill(CGRect(x: 0, y: 240, width: 640, height: 240)) }
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), store = VectorStore(url: url)
        for (id, image) in [("kreis", circle), ("video#1", meadow)] { let v = await MeaningModel.shared.vector(image, orientation: .up); store.append([(id, try XCTUnwrap(v))]) }
        let again = VectorStore(url: url)
        XCTAssertEqual(again.ids, ["kreis", "video#1"])
        for (words, wanted) in [("ein roter Kreis", "kreis"), ("grüne Wiese unter blauem Himmel", "video")] {
            let q = await MeaningModel.shared.query(words), s = again.scores(try XCTUnwrap(q))
            XCTAssertEqual(s.max { $0.value < $1.value }?.key, wanted, "\(words): \(s)")
        }
    }

    func testDescriptionsAreUnderstood() {
        let me = (id: "ich", name: "Alex"), people = [(id: "ich", name: "Alex"), (id: "b", name: "Bea")]
        let a = SearchParser.parse("Schöne Momente mit mir und meinem Roller", people: people, places: [], me: me)
        XCTAssertEqual(a.people, ["ich"]); XCTAssertEqual(a.scene, "Roller"); XCTAssertFalse(a.needsMe)
        XCTAssertTrue(SearchParser.parse("ich am Strand", people: [], places: []).needsMe)
        let b = SearchParser.parse("Zeig mir Bea auf dem Fahrrad im Sommer 2021", people: people, places: [], me: me, now: Date(timeIntervalSince1970: 1_790_000_000))
        XCTAssertEqual(b.people, ["b"]); XCTAssertEqual(b.scene, "Fahrrad"); XCTAssertEqual(b.years, [2021]); XCTAssertEqual(b.months, [6, 7, 8])
        XCTAssertEqual(SearchParser.parse("Kind auf dem Fahrrad", people: [], places: []).scene, "Kind auf dem Fahrrad")
        XCTAssertTrue(SearchParser.parse("Live-Fotos", people: [], places: []).onlyLive)
    }

    func testOnlyClearMatchesCount() {
        let r = Meaning.sort(["a": 0.109, "b": 0.094, "c": 0.059, "d": 0.03, "e": 0.01])
        XCTAssertEqual(r.sure, ["a", "b", "c"]); XCTAssertTrue(r.maybe.isEmpty)
        XCTAssertTrue(Meaning.sort(["a": 0.02]).sure.isEmpty)
        XCTAssertEqual(Meaning.sort(["a": 0.04]).maybe, ["a"])
    }
}
