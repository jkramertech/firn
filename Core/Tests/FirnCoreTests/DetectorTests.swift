import XCTest
@testable import FirnCore

/// A track laid out by hand: one fix a second along straight legs.
struct Trail {
    var points: [Point] = []
    var t = 1_700_000_000.0, x = 0.0, y = 0.0, alt = 1500.0

    mutating func go(_ metres: Double, climb: Double, speed: Double, turn: Double = 0) {
        let n = Int(metres / speed)
        for i in 0..<max(1, n) {
            let side = turn * sin(Double(i) / 6)
            t += 1; y += climb >= 0 ? speed : -speed; x += side; alt += climb / Double(n)
            fix(speed)
        }
    }

    mutating func wait(_ seconds: Int) { for i in 0..<seconds { t += 1; x += sin(Double(i)) * 0.5; fix(0) } }

    private mutating func fix(_ v: Double) {
        let noise = sin(t * 1.7) * 0.6
        points.append(Point(t: t, lat: 46.5 + y / Geo.metresPerDegree, lon: 8.5 + x / (Geo.metresPerDegree * cos(46.5 * .pi / 180)),
                            alt: Float(alt + noise), speed: Float(v), acc: 5, vacc: 4))
    }
}

final class DetectorTests: XCTestCase {
    func kinds(_ s: [Segment]) -> [Kind] { s.map(\.kind) }

    func testLiftsRunsAndBreak() {
        var a = Trail()
        a.wait(60)
        a.go(1500, climb: 400, speed: 5); a.go(2000, climb: -400, speed: 12, turn: 3)
        a.wait(900)
        a.go(1500, climb: 400, speed: 5); a.wait(40); a.go(2000, climb: -400, speed: 14, turn: 3)
        let r = Detector.analyse(a.points, pistes: nil).segments
        XCTAssertEqual(kinds(r), [.lift, .run, .pause, .lift, .run])
        let t = Totals(r, span: a.points.last!.t - a.points[0].t)
        XCTAssertEqual(t.descent, 800, accuracy: 25)
        XCTAssertEqual(t.maxSpeed, 14, accuracy: 0.01)
        XCTAssertEqual(t.pauseTime, 900, accuracy: 30)
    }

    func testStopsAndBumpsDoNotSplitARun() {
        var a = Trail()
        a.go(1500, climb: 400, speed: 5)
        a.go(800, climb: -200, speed: 12); a.wait(120); a.go(300, climb: -40, speed: 10)
        // Rolling over a hump on the way down.
        for _ in 0..<12 { a.y -= 24; a.go(1, climb: 1.7, speed: 1) }
        a.go(800, climb: -160, speed: 12)
        XCTAssertEqual(kinds(Detector.analyse(a.points, pistes: nil).segments), [.lift, .run])
    }

    func testTouring() {
        var a = Trail()
        a.go(2500, climb: 600, speed: 0.9); a.wait(420); a.go(3000, climb: -600, speed: 9, turn: 2)
        let r = Detector.analyse(a.points, pistes: nil).segments
        XCTAssertEqual(kinds(r), [.climb, .pause, .run])
        XCTAssertEqual(r[0].up, 600, accuracy: 20)
    }

    func testCorrection() {
        var a = Trail()
        a.go(1500, climb: 400, speed: 5); a.go(2000, climb: -400, speed: 12)
        let run = Detector.analyse(a.points, pistes: nil).segments[1]
        let r = Detector.analyse(a.points, pistes: nil, corrections: [Correction(start: run.start, end: run.end, kind: .lift)]).segments
        XCTAssertEqual(kinds(r), [.lift, .lift])
        XCTAssertEqual(r[1].down, 400, accuracy: 20)
        XCTAssertEqual(kinds(Detector.analyse(a.points, pistes: nil, corrections: [Correction(start: run.start, end: run.end, kind: nil)]).segments), [.lift])
    }

    func testNow() {
        var a = Trail()
        a.go(300, climb: 80, speed: 5)
        XCTAssertEqual(Detector.now(a.points, before: .pause), .lift)
        a.go(500, climb: -100, speed: 12)
        XCTAssertEqual(Detector.now(a.points, before: .lift), .run)
        a.wait(300)
        XCTAssertEqual(Detector.now(a.points, before: .run), .pause)
        a.go(60, climb: 15, speed: 0.9)
        XCTAssertEqual(Detector.now(a.points, before: .pause), .climb)
    }

    func testBrokenInputIsHarmless() {
        XCTAssertTrue(Detector.analyse([], pistes: nil).segments.isEmpty)
        let p = Point(t: 1, lat: 46, lon: 8, alt: 1, speed: -1, acc: -1, vacc: -1)
        XCTAssertTrue(Detector.analyse([Point](repeating: p, count: 50), pistes: nil).segments.isEmpty)
    }
}
