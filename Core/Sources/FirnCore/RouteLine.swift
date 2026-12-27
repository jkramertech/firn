/// A continuous piece of a recorded route. A single run may have several pieces if GPS dropped out.
public struct RouteLine: Sendable, Equatable {
    public let kind: Kind
    public let segmentStart: Double
    public let points: [Point]

    public static func make(points: [Point], segments: [Segment]) -> [RouteLine] {
        let fixes = Detector.clean(points)
        guard let first = fixes.first, let last = fixes.last else { return [] }
        var legs = segments.filter { $0.kind != .pause }
        // A saved walk or the first moments of recording may not have any classified legs yet.
        if legs.isEmpty { legs = [Segment(kind: .pause, start: first.t, end: last.t)] }
        var lines: [RouteLine] = []
        var cursor = 0
        for leg in legs {
            while cursor < fixes.count && fixes[cursor].t < leg.start { cursor += 1 }
            var part: [Point] = []
            func flush() {
                if part.count >= 2 { lines.append(RouteLine(kind: leg.kind, segmentStart: leg.start, points: part)) }
                part = []
            }
            for p in fixes[cursor...] {
                if p.t > leg.end { break }
                if let previous = part.last {
                    if p.t - previous.t >= 60 { flush() }
                    else if p.lat == previous.lat && p.lon == previous.lon { continue }
                }
                part.append(p)
            }
            flush()
        }
        return lines
    }
}
