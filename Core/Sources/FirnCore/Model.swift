import Foundation

/// One GPS fix. Speed in m/s, below zero when the phone had none.
public struct Point: Equatable, Sendable {
    public var t: Double
    public var lat: Double
    public var lon: Double
    public var alt: Float
    public var speed: Float
    public var acc: Float
    public var vacc: Float

    public init(t: Double, lat: Double, lon: Double, alt: Float, speed: Float, acc: Float, vacc: Float) {
        self.t = t; self.lat = lat; self.lon = lon; self.alt = alt; self.speed = speed; self.acc = acc; self.vacc = vacc
    }

    public func distance(to o: Point) -> Double { Geo.distance(lat, lon, o.lat, o.lon) }
}

public enum Geo {
    public static let metresPerDegree = 111_195.0
    /// Flat-earth distance, exact enough for anything that fits on a mountain.
    public static func distance(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let y = (lat2 - lat1) * metresPerDegree
        let x = (lon2 - lon1) * metresPerDegree * cos((lat1 + lat2) / 2 * .pi / 180)
        return (x * x + y * y).squareRoot()
    }
}

/// Points as fixed 40-byte records, so a recording can be appended to and survives being cut off.
public enum PointFile {
    public static let size = 40

    public static func encode(_ points: [Point]) -> Data {
        var d = Data(capacity: points.count * size)
        for p in points {
            for v in [p.t, p.lat, p.lon] { withUnsafeBytes(of: v.bitPattern.littleEndian) { d.append(contentsOf: $0) } }
            for v in [p.alt, p.speed, p.acc, p.vacc] { withUnsafeBytes(of: v.bitPattern.littleEndian) { d.append(contentsOf: $0) } }
        }
        return d
    }

    public static func decode(_ data: Data) -> [Point] {
        data.withUnsafeBytes { b in
            (0..<(b.count / size)).compactMap { i in
                let o = i * size
                func d(_ k: Int) -> Double { Double(bitPattern: UInt64(littleEndian: b.loadUnaligned(fromByteOffset: o + k, as: UInt64.self))) }
                func f(_ k: Int) -> Float { Float(bitPattern: UInt32(littleEndian: b.loadUnaligned(fromByteOffset: o + k, as: UInt32.self))) }
                let p = Point(t: d(0), lat: d(8), lon: d(16), alt: f(24), speed: f(28), acc: f(32), vacc: f(36))
                return p.t.isFinite && abs(p.lat) <= 90 && abs(p.lon) <= 180 && p.alt.isFinite ? p : nil
            }
        }
    }
}

public enum Kind: String, Codable, Sendable, CaseIterable {
    case run, lift, climb, pause
}

/// Part of a run or lift on one named line of the piste map.
public struct Piece: Codable, Hashable, Sendable {
    public var name: String
    public var grade: Int
    public var metres: Double
}

public struct Segment: Codable, Hashable, Identifiable, Sendable {
    public var kind: Kind
    public var start: Double
    public var end: Double
    public var distance = 0.0
    public var up = 0.0
    public var down = 0.0
    public var top = 0.0
    public var bottom = 0.0
    public var maxSpeed = 0.0
    /// Seconds in motion, without breaks and standing around.
    public var moving = 0.0
    public var maxSlope = 0.0
    public var pieces: [Piece] = []
    public var liftType = 0
    public var area: String?

    public var id: Double { start }
    public var duration: Double { end - start }
    public var averageSpeed: Double { moving > 0 ? distance / moving : 0 }
    public var slope: Double { distance > 0 ? atan((kind == .run ? down : up) / distance) * 180 / .pi : 0 }
    public var grade: Int { pieces.filter { $0.grade > 0 }.max { $0.metres < $1.metres }?.grade ?? 0 }

    public var name: String? {
        var seen: [String] = []
        for p in pieces where !p.name.isEmpty {
            // "1 Express (Valley-Middle)" and "1 Express (Middle-Top)" ridden in one go are just "1 Express".
            let base = p.name.components(separatedBy: " (")[0]
            if kind == .lift, let i = seen.firstIndex(where: { $0.components(separatedBy: " (")[0] == base }) { if seen[i] != p.name { seen[i] = base } }
            else if !seen.contains(p.name) { seen.append(p.name) }
        }
        return seen.isEmpty ? nil : seen.joined(separator: ", ")
    }

    public init(kind: Kind, start: Double, end: Double) { self.kind = kind; self.start = start; self.end = end }
}

public struct Totals: Codable, Hashable, Sendable {
    public var runs = 0
    public var lifts = 0
    public var climbs = 0
    public var descent = 0.0
    public var liftAscent = 0.0
    public var climbAscent = 0.0
    public var skiDistance = 0.0
    public var liftDistance = 0.0
    public var climbDistance = 0.0
    public var maxSpeed = 0.0
    public var skiTime = 0.0
    public var liftTime = 0.0
    public var climbTime = 0.0
    public var pauseTime = 0.0
    public var waitTime = 0.0
    public var top = 0.0
    public var bottom = 0.0
    public var maxSlope = 0.0
    public var longestRun = 0.0
    public var biggestDrop = 0.0

    public var distance: Double { skiDistance + liftDistance + climbDistance }
    public var averageSpeed: Double { skiTime > 0 ? skiDistance / skiTime : 0 }
    public init() {}

    public init(_ segments: [Segment], span: Double) {
        for s in segments {
            switch s.kind {
            case .run:
                runs += 1; descent += s.down; skiDistance += s.distance; skiTime += s.moving
                maxSpeed = max(maxSpeed, s.maxSpeed); maxSlope = max(maxSlope, s.maxSlope)
                longestRun = max(longestRun, s.distance); biggestDrop = max(biggestDrop, s.down)
            case .lift: lifts += 1; liftAscent += s.up; liftDistance += s.distance; liftTime += s.duration
            case .climb: climbs += 1; climbAscent += s.up; climbDistance += s.distance; climbTime += s.moving
            case .pause: pauseTime += s.duration
            }
        }
        let used = segments.filter { $0.kind != .pause }
        top = used.map(\.top).max() ?? 0
        bottom = used.map(\.bottom).min() ?? 0
        waitTime = max(0, span - skiTime - liftTime - climbTime - pauseTime)
    }
}

/// A correction by hand: whatever was detected around the middle of this span is this kind, or nothing.
public struct Correction: Codable, Hashable, Sendable {
    public var start: Double
    public var end: Double
    public var kind: Kind?
    public init(start: Double, end: Double, kind: Kind?) { self.start = start; self.end = end; self.kind = kind }
}

/// What another app had stored for an imported day.
public struct Original: Codable, Hashable, Sendable {
    public var source: String
    public var maxSpeed: Double
    public var descent: Double
    public var distance: Double
    public var runs: Int
}

public struct Day: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var start: Double
    public var end: Double
    public var zone: Int
    public var title: String?
    public var note = ""
    public var area: String?
    public var segments: [Segment] = []
    public var totals = Totals()
    public var corrections: [Correction] = []
    public var trimStart: Double?
    public var trimEnd: Double?
    public var original: Original?
    /// Altitude over the day, 0 to 1, for the silhouette of its poster.
    public var ridge: [Double] = []
    public var analysis = 0

    public init(id: UUID = UUID(), start: Double, end: Double, zone: Int) {
        self.id = id; self.start = start; self.end = end; self.zone = zone
    }

    public var date: Date { Date(timeIntervalSince1970: start) }
    public var timeZone: TimeZone { TimeZone(secondsFromGMT: zone) ?? .current }

    /// The year a season starts in. Seasons turn over on 1 July.
    public var season: Int {
        var c = Calendar(identifier: .gregorian); c.timeZone = timeZone
        let d = c.dateComponents([.year, .month], from: date)
        return d.month! >= 7 ? d.year! : d.year! - 1
    }

    public static let currentAnalysis = 1

    /// Works everything out again from the points.
    public mutating func analyse(_ points: [Point], pistes: PisteMap?) {
        let used = points.filter { $0.t >= (trimStart ?? -.infinity) && $0.t <= (trimEnd ?? .infinity) }
        let a = Detector.analyse(used, pistes: pistes, corrections: corrections)
        segments = a.segments
        start = trimStart ?? used.first?.t ?? start
        end = trimEnd ?? used.last?.t ?? end
        totals = Totals(segments, span: end - start)
        ridge = a.ridge
        var metres: [String: Double] = [:]
        for s in segments { if let n = s.area { metres[n, default: 0] += s.distance } }
        area = metres.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        analysis = Day.currentAnalysis
    }
}
