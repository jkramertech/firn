import Foundation

/// The runs, lifts and ski tours of the Alps, written by tools/build_pistes.py.
public final class PisteMap: @unchecked Sendable {
    public enum Line: UInt8, Sendable { case run, lift, tour }

    public struct Feature: Sendable {
        public let kind: Line
        /// Difficulty of a run (1 novice to 7 extreme) or type of a lift, 0 unknown.
        public let grade: Int
        public let isArea: Bool
        public let name: String
        public let area: Int
        let first: Int
        let count: Int
        public let west, south, east, north: Int32
    }

    public struct Area: Sendable { public let name: String; public let west, south, east, north: Double }

    public struct Match: Sendable { public var pieces: [Piece] = []; public var liftType = 0; public var area: String? }

    public private(set) var features: [Feature] = []
    public private(set) var areas: [Area] = []
    private var xy: [Int32] = []
    private var grid: [Int64: [Int32]] = [:]
    private static let cell: Int32 = 500

    public init?(_ data: Data) {
        var ok = false
        data.withUnsafeBytes { b in
            var o = 0
            func has(_ n: Int) -> Bool { o + n <= b.count }
            func u8() -> Int { defer { o += 1 }; return Int(b[o]) }
            func u16() -> Int { defer { o += 2 }; return Int(UInt16(littleEndian: b.loadUnaligned(fromByteOffset: o, as: UInt16.self))) }
            func i16() -> Int32 { defer { o += 2 }; return Int32(Int16(littleEndian: b.loadUnaligned(fromByteOffset: o, as: Int16.self))) }
            func u32() -> Int { defer { o += 4 }; return Int(UInt32(littleEndian: b.loadUnaligned(fromByteOffset: o, as: UInt32.self))) }
            func i32() -> Int32 { defer { o += 4 }; return Int32(littleEndian: b.loadUnaligned(fromByteOffset: o, as: Int32.self)) }
            guard has(12), b[0] == 0x46, b[1] == 0x49, b[2] == 0x52, b[3] == 0x4e else { return }
            o = 4
            guard u32() == 1 else { return }
            var strings: [String] = []
            for _ in 0..<u32() { guard has(2) else { return }; let n = u16(); guard has(n) else { return }; strings.append(String(decoding: b[o..<(o + n)], as: UTF8.self)); o += n }
            guard has(4) else { return }
            for _ in 0..<u32() {
                guard has(20) else { return }
                let n = u32(), w = i32(), s = i32(), e = i32(), t = i32()
                guard n < strings.count else { return }
                areas.append(Area(name: strings[n], west: Double(w) / 1e5, south: Double(s) / 1e5, east: Double(e) / 1e5, north: Double(t) / 1e5))
            }
            guard has(4) else { return }
            let n = u32()
            features.reserveCapacity(n)
            for f in 0..<n {
                guard has(24) else { return }
                let kind = Line(rawValue: UInt8(u8())) ?? .run, grade = u8(), flags = u8(); _ = u8()
                let name = u32(), area = u32(), count = u16(); _ = u16()
                var x = i32(), y = i32()
                guard name < strings.count, count > 0, has((count - 1) * 4) else { return }
                let first = xy.count / 2
                var (w, s, e, t) = (x, y, x, y), last: Int64 = -1
                xy.append(x); xy.append(y)
                for k in 0..<count {
                    let (px, py) = (x, y)
                    if k > 0 { x += i16(); y += i16(); xy.append(x); xy.append(y); w = min(w, x); s = min(s, y); e = max(e, x); t = max(t, y) }
                    let steps = max(1, max(abs(x - px), abs(y - py)) / 250)
                    for q in 1...steps {
                        let key = PisteMap.key((px + (x - px) * q / steps) / PisteMap.cell, (py + (y - py) * q / steps) / PisteMap.cell)
                        if key != last { grid[key, default: []].append(Int32(f)); last = key }
                    }
                }
                features.append(Feature(kind: kind, grade: grade, isArea: flags & 1 == 1, name: strings[name],
                                        area: area == 0xffffffff ? -1 : area, first: first, count: count, west: w, south: s, east: e, north: t))
            }
            ok = true
        }
        if !ok { return nil }
    }

    private static func key(_ x: Int32, _ y: Int32) -> Int64 { Int64(x) << 32 | Int64(UInt32(bitPattern: y)) }

    public func coordinates(_ i: Int) -> [(lat: Double, lon: Double)] {
        let f = features[i]
        return (f.first..<(f.first + f.count)).map { (Double(xy[$0 * 2 + 1]) / 1e5, Double(xy[$0 * 2]) / 1e5) }
    }

    /// Lines that touch the box, for drawing.
    public func lines(west: Double, south: Double, east: Double, north: Double) -> [Int] {
        let (w, s, e, n) = (Int32(max(-180, west) * 1e5), Int32(max(-90, south) * 1e5), Int32(min(180, east) * 1e5), Int32(min(90, north) * 1e5))
        return features.indices.filter { let f = features[$0]; return f.west <= e && f.east >= w && f.south <= n && f.north >= s }
    }

    public func areaName(_ i: Int) -> String? { i >= 0 && i < areas.count ? areas[i].name : nil }

    /// The ski area around a place, the smallest if there are several.
    public func area(lat: Double, lon: Double) -> Area? {
        let m = 0.01
        return areas.filter { lon > $0.west - m && lon < $0.east + m && lat > $0.south - m && lat < $0.north + m }
            .min { ($0.east - $0.west) * ($0.north - $0.south) < ($1.east - $1.west) * ($1.north - $1.south) }
    }

    private func near(_ lat: Double, _ lon: Double, _ kind: Line) -> Set<Int32> {
        let x = Int32(lon * 1e5) / PisteMap.cell, y = Int32(lat * 1e5) / PisteMap.cell
        var out = Set<Int32>()
        for dx in Int32(-1)...1 { for dy in Int32(-1)...1 { for f in grid[PisteMap.key(x + dx, y + dy)] ?? [] where features[Int(f)].kind == kind { out.insert(f) } } }
        return out
    }

    /// Distance to a line and how far along it the closest place is, both in metres.
    func project(_ lat: Double, _ lon: Double, _ i: Int) -> (off: Double, along: Double) {
        let f = features[i], k = cos(lat * .pi / 180) * Geo.metresPerDegree / 1e5, m = Geo.metresPerDegree / 1e5
        let ox = lon * 1e5, oy = lat * 1e5
        var best = Double.infinity, at = 0.0, along = 0.0
        var ax = (Double(xy[f.first * 2]) - ox) * k, ay = (Double(xy[f.first * 2 + 1]) - oy) * m
        var inside = false
        for j in (f.first + 1)..<max(f.first + 1, f.first + f.count) {
            let bx = (Double(xy[j * 2]) - ox) * k, by = (Double(xy[j * 2 + 1]) - oy) * m
            let dx = bx - ax, dy = by - ay, l = dx * dx + dy * dy
            let t = l > 0 ? max(0, min(1, -(ax * dx + ay * dy) / l)) : 0
            let cx = ax + t * dx, cy = ay + t * dy, d = (cx * cx + cy * cy).squareRoot(), len = l.squareRoot()
            if d < best { best = d; at = along + t * len }
            if f.isArea && (ay > 0) != (by > 0) && ax + (0 - ay) / (by - ay) * dx > 0 { inside.toggle() }
            along += len; ax = bx; ay = by
        }
        return (inside ? min(best, 8) : best, at)
    }

    func length(_ i: Int) -> Double {
        let c = coordinates(i)
        return zip(c, c.dropFirst()).reduce(0) { $0 + Geo.distance($1.0.lat, $1.0.lon, $1.1.lat, $1.1.lon) }
    }

    /// Thins a track to a point about every so many metres.
    private func thin(_ p: [Point], _ step: Double) -> [(Point, Double)] {
        guard var l = p.first else { return [] }
        var out = [(l, 0.0)]
        for q in p.dropFirst() { let d = q.distance(to: l); if d >= step { out.append((q, d)); l = q } }
        return out
    }

    private func follow(_ track: [Point], _ kind: Line, reach: Double, step: Double) -> [(line: Int, metres: Double)] {
        var out: [(line: Int, metres: Double)] = [], current = -1
        for (p, d) in thin(track, step) {
            var best = -1, off = reach
            for f in near(p.lat, p.lon, kind) {
                var o = project(p.lat, p.lon, Int(f)).off
                if o > reach { continue }
                // Stay on the same line at crossings, and prefer a named one next to an unnamed one.
                if Int(f) == current { o -= 12 } else if current >= 0 && features[Int(f)].name == features[current].name && !features[Int(f)].name.isEmpty { o -= 10 }
                if features[Int(f)].name.isEmpty { o += 8 }
                if o < off { off = o; best = Int(f) }
            }
            current = best
            if let l = out.last, l.line == best { out[out.count - 1].metres += min(d, 500) } else { out.append((best, min(d, 500))) }
        }
        return out
    }

    private func match(_ track: [Point], _ kind: Line, reach: Double, step: Double, share: Double) -> Match {
        let steps = follow(track, kind, reach: reach, step: step)
        let total = steps.reduce(0) { $0 + $1.metres }
        var names: [String] = [], metres: [String: Double] = [:], grades: [String: [Int: Double]] = [:], areaMetres: [Int: Double] = [:]
        for s in steps where s.line >= 0 {
            let f = features[s.line]
            if metres[f.name] == nil { names.append(f.name) }
            metres[f.name, default: 0] += s.metres
            grades[f.name, default: [:]][f.grade, default: 0] += s.metres
            if f.area >= 0 { areaMetres[f.area, default: 0] += s.metres }
        }
        var m = Match()
        m.pieces = names.filter { metres[$0]! >= min(400, max(100, total * share)) }.map { n in
            Piece(name: n, grade: grades[n]!.max { ($0.value, $1.key) < ($1.value, $0.key) }!.key, metres: metres[n]!.rounded())
        }
        m.area = areaMetres.max { ($0.value, $1.key) < ($1.value, $0.key) }.flatMap { areaName($0.key) }
        return m
    }

    func matchRun(_ track: [Point]) -> Match { match(track, .run, reach: 40, step: 15, share: 0.15) }
    func matchTour(_ track: [Point]) -> Match { match(track, .tour, reach: 60, step: 25, share: 0.3) }

    func matchLift(_ track: [Point]) -> Match {
        var m = match(track, .lift, reach: 45, step: 20, share: 0.2)
        m.liftType = m.pieces.max { $0.metres < $1.metres }?.grade ?? 0
        for i in m.pieces.indices { m.pieces[i].grade = 0 }
        return m
    }

    /// Whether a way up stays on the line of a lift for most of its length.
    func followsLift(_ track: [Point]) -> Bool {
        let steps = follow(track, .lift, reach: 30, step: 20), total = steps.reduce(0) { $0 + $1.metres }
        guard total > 60 else { return false }
        // A walk up below a drag lift is slower than the lift.
        let time = track.last!.t - track.first!.t
        guard total / max(1, time) > 1.1 else { return false }
        return steps.filter { $0.line >= 0 }.reduce(0) { $0 + $1.metres } > total * 0.7
    }

    /// Where a way down follows a gondola, cable car or train from its top to its bottom station.
    func ridesDown(_ track: [Point]) -> [(Int, Int)] {
        guard track.count > 5 else { return [] }
        var seen = Set<Int32>()
        for (p, _) in thin(track, 300) { seen.formUnion(near(p.lat, p.lon, .lift)) }
        var out: [(Int, Int)] = []
        for f in seen where [1, 2, 3, 4, 11, 12].contains(features[Int(f)].grade) {
            let i = Int(f), len = length(i)
            guard len > 300 else { continue }
            var a = -1, from = 0.0, last = 0.0, sum = 0.0, count = 0.0
            func close(_ b: Int) {
                if a >= 0, abs(last - from) > len * 0.75, b - a > 4, sum / count < 9 { out.append((a, b)) }
                a = -1
            }
            for (k, p) in track.enumerated() {
                let (off, along) = project(p.lat, p.lon, i)
                if off < 25 {
                    if a < 0 { a = k; from = along; sum = 0; count = 0 }
                    last = along; sum += off; count += 1
                } else if a >= 0 { close(k - 1) }
            }
            if a >= 0 { close(track.count - 1) }
        }
        return out.sorted { $0.1 - $0.0 > $1.1 - $1.0 }
    }
}
