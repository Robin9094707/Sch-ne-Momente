import XCTest
@testable import SchoeneMomente

final class LayoutTests: XCTestCase {
    private let canvases = [CGSize(width: 1920, height: 1080), CGSize(width: 402, height: 874), CGSize(width: 1024, height: 1366), CGSize(width: 3440, height: 1440)]

    private func items(_ n: Int, seed: UInt64) -> [LayoutItem] {
        var r = SeededRandom(seed)
        return (0..<n).map { _ in LayoutItem(aspect: [0.75, 1.333, 1, 0.5625, 1.777].randomElement(using: &r)!, focus: CGRect(x: 0.3, y: 0.2, width: 0.3, height: 0.3)) }
    }

    func testCoversCanvasWithoutOverlap() {
        for size in canvases { for n in 1...12 { for seed in 0..<3 as Range<UInt64> {
            let rects = LayoutEngine.mosaic(items: items(n, seed: seed), in: size, gap: 0, margin: 0, seed: seed)
            XCTAssertEqual(rects.count, n)
            XCTAssertEqual(rects.reduce(0) { $0 + $1.width * $1.height }, size.width * size.height, accuracy: size.width * size.height * 0.001)
            for i in 0..<n { for j in 0..<i {
                let x = rects[i].intersection(rects[j])
                XCTAssertTrue(x.isNull || x.width * x.height < 1)
            } }
        } } }
    }

    func testFillAlwaysCoversCell() {
        for aspect in [0.5, 1, 2] as [CGFloat] { for cell in [CGSize(width: 300, height: 100), CGSize(width: 100, height: 300)] { for x in [0, 0.5, 0.9] as [CGFloat] {
            let r = LayoutEngine.fill(aspect: aspect, cell: cell, focus: CGRect(x: x, y: x, width: 0.1, height: 0.1))
            XCTAssertTrue(r.insetBy(dx: -0.01, dy: -0.01).contains(CGRect(origin: .zero, size: cell)))
        } } }
    }

    func testCaptionParsing() {
        XCTAssertEqual(CaptionService.parse("**TITEL:** \"Am Meer\"\nSATZ: Wind im Haar."), Caption(title: "Am Meer", text: "Wind im Haar."))
        XCTAssertNil(CaptionService.parse("irgendwas"))
    }

    func testMusicIsBundled() { for t in Track.allCases { XCTAssertNotNil(t.url, t.rawValue) } }

    func testPeopleBridgeNeverCrashes() {
        _ = SMPeopleBridge.persons()
        XCTAssertTrue(SMPeopleBridge.assets(forPersonIdentifier: "gibt-es-nicht").isEmpty)
    }
}
