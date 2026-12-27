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
        for good in ["Ihr und der viel zu große Kuchen", "Wind im Haar", "Euer Abend am Meer"] { XCTAssertTrue(CaptionPrompt.isLovely(Caption(title: good, text: "")), good) }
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
}
