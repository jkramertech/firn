import XCTest
import FirnCore

final class RouteLineTests: XCTestCase {
    func testKeepsRepeatedRunsSeparateWithoutConnectingBreaks() {
        var trail = Trail()
        trail.go(500, climb: -100, speed: 10)
        trail.wait(350)
        trail.go(500, climb: 100, speed: 5)
        trail.go(500, climb: -100, speed: 10)
        let segments = Detector.analyse(trail.points, pistes: nil).segments
        let lines = RouteLine.make(points: trail.points, segments: segments)
        XCTAssertEqual(lines.map(\.kind), [.run, .lift, .run])
        for (line, leg) in zip(lines, segments.filter { $0.kind != .pause }) {
            XCTAssertEqual(line.segmentStart, leg.start)
            XCTAssertEqual(line.points.first?.t, leg.start)
            XCTAssertEqual(line.points.last?.t, leg.end)
        }
    }

    func testGPSGapDoesNotDrawAnInventedShortcut() {
        var trail = Trail()
        trail.go(100, climb: -30, speed: 10)
        trail.t += 120
        trail.y -= 800
        trail.go(100, climb: -30, speed: 10)
        let run = Segment(kind: .run, start: trail.points.first!.t, end: trail.t)
        let lines = RouteLine.make(points: trail.points, segments: [run])
        XCTAssertEqual(lines.map { $0.points.count }, [10, 10])
        XCTAssertEqual(lines.map(\.segmentStart), [run.start, run.start])
    }

    func testNoRunsStillShowsRecordedMovement() {
        var trail = Trail()
        trail.go(50, climb: 0, speed: 1)
        XCTAssertEqual(RouteLine.make(points: trail.points, segments: []).first?.points, trail.points)
        XCTAssertTrue(RouteLine.make(points: [], segments: []).isEmpty)
    }
}
