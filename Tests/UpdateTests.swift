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
                for p in [0.999, 1.0] {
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
}
