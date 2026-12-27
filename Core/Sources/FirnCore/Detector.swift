import Foundation

/// Turns a track into runs, lifts, climbs and breaks.
///
/// The altitude is cut into legs up and legs down. A leg up is a lift when it follows a known lift, or when it is
/// steady and straight; it is a climb when it is slow; anything else is a bump within a run. A run is everything
/// between two lifts or climbs.
public enum Detector {
    public struct Result: Sendable { public var segments: [Segment]; public var ridge: [Double] }

    static let bump = 14.0
    static let pauseTime = 300.0
    static let pauseRadius = 60.0

    public static func analyse(_ raw: [Point], pistes: PisteMap?, corrections: [Correction] = []) -> Result {
        let p = clean(raw)
        guard p.count > 5 else { return Result(segments: [], ridge: []) }
        let track = Track(p)
        var legs: [(Kind, Int, Int)] = []
        for (up, a, b) in turns(track.alt) {
            guard up else { add(&legs, .run, a, b); continue }
            for (k, x, y) in classify(track, a, b, pistes) { add(&legs, k, x, y) }
        }
        if let pistes { legs = legs.flatMap { $0.0 == .run ? ridesDown(track, $0.1, $0.2, pistes) : [$0] } }
        for c in corrections {
            let mid = (c.start + c.end) / 2
            for i in legs.indices where p[legs[i].1].t <= mid && p[legs[i].2].t >= mid {
                if let k = c.kind { legs[i].0 = k } else { legs[i].0 = .pause }
            }
        }
        // What was corrected to nothing is dropped; neighbours that became alike are one.
        var joined: [(Kind, Int, Int)] = []
        for l in legs where l.0 != .pause {
            if l.0 == .run, let last = joined.last, last.0 == .run, last.2 >= l.1 - 1 { joined[joined.count - 1].2 = l.2 } else { joined.append(l) }
        }
        let still = pauses(track)
        joined = joinRides(track, joined, pistes)
        var out: [Segment] = []
        for (kind, a, b) in joined {
            guard var (x, y) = trim(track, kind, a, b) else { continue }
            // A break at either end does not belong to the run or ride.
            for (i, j) in still where i < y && j > x && p[i].distance(to: p[j]) < 400 {
                if i <= x + 3 && j < y { x = j } else if j >= y - 3 && i > x { y = i }
            }
            guard y > x + 1 else { continue }
            var s = measure(track, kind, x, y, leg: (a, b))
            if kind == .run && (s.down < bump || s.distance < 80) { continue }
            if kind != .run && s.up + s.down < bump { continue }
            if let pistes {
                let line = stride(from: x, through: y, by: 1).map { p[$0] }
                let m = kind == .run ? pistes.matchRun(line) : kind == .lift ? pistes.matchLift(line) : pistes.matchTour(line)
                s.pieces = m.pieces; s.liftType = m.liftType; s.area = m.area
            }
            out.append(s)
        }
        for (a, b) in still {
            let (from, to) = (p[a].t, p[b].t)
            if out.contains(where: { $0.kind == .lift && $0.start < to - 60 && $0.end > from + 60 }) { continue }
            out.append(Segment(kind: .pause, start: from, end: to))
        }
        out.sort { $0.start < $1.start }
        return Result(segments: out, ridge: ridge(track))
    }

    /// A ride over a hump, past a mid station or through a moment of bad altitude is still one ride.
    private static func joinRides(_ t: Track, _ legs: [(Kind, Int, Int)], _ pistes: PisteMap?) -> [(Kind, Int, Int)] {
        var out: [(Kind, Int, Int)] = []
        var i = 0
        while i < legs.count {
            let l = legs[i]
            if l.0 == .lift, let last = out.last, last.0 == .lift, same(t, last, l, pistes, gap: 180) { out[out.count - 1].2 = l.2; i += 1; continue }
            if l.0 == .run, let last = out.last, last.0 == .lift, i + 1 < legs.count, legs[i + 1].0 == .lift, t.p[l.2].t - t.p[l.1].t < 180,
               // Further up the same lift, not back at its bottom for another go.
               t.p[last.1].distance(to: t.p[legs[i + 1].1]) > 0.6 * t.p[last.1].distance(to: t.p[last.2]), same(t, last, legs[i + 1], pistes, gap: 240) {
                out[out.count - 1].2 = legs[i + 1].2; i += 2; continue
            }
            out.append(l); i += 1
        }
        return out
    }

    private static func same(_ t: Track, _ a: (Kind, Int, Int), _ b: (Kind, Int, Int), _ pistes: PisteMap?, gap: Double) -> Bool {
        guard t.p[b.1].t - t.p[a.2].t < gap, (t.alt[a.2] > t.alt[a.1]) == (t.alt[b.2] > t.alt[b.1]) else { return false }
        let x = pistes?.matchLift(Array(t.p[a.1...a.2])).pieces.last?.name, y = pistes?.matchLift(Array(t.p[b.1...b.2])).pieces.first?.name
        return x == y && (x != nil || t.p[b.1].t - t.p[a.2].t < 60)
    }

    private static func add(_ legs: inout [(Kind, Int, Int)], _ k: Kind, _ a: Int, _ b: Int) {
        if k == .run, let l = legs.last, l.0 == .run { legs[legs.count - 1].2 = b } else { legs.append((k, a, b)) }
    }

    /// Drops fixes that cannot be right: no accuracy, going back in time, jumps.
    static func clean(_ raw: [Point]) -> [Point] {
        var out: [Point] = []
        out.reserveCapacity(raw.count)
        for p in raw where p.acc >= 0 && p.acc <= 80 {
            if let l = out.last {
                let dt = p.t - l.t
                if dt <= 0.2 { continue }
                if p.distance(to: l) / dt > 60 && dt < 60 { continue }
            }
            out.append(p)
        }
        return out
    }

    struct Track {
        let p: [Point]
        let alt: [Double]
        /// Less smoothed, for tops and bottoms.
        let fine: [Double]
        /// Metres travelled up to each point, without the jitter of standing still.
        let run: [Double]
        let speed: [Double]

        init(_ p: [Point]) {
            self.p = p
            let n = p.count
            var med = [Double](repeating: 0, count: n)
            for i in 0..<n {
                let a = max(0, i - 2), b = min(n - 1, i + 2)
                med[i] = p[a...b].map { Double($0.alt) }.sorted()[(b - a) / 2]
            }
            var s = med, lo = 0, hi = 0, sum = 0.0
            for i in 0..<n {
                while hi < n && p[hi].t <= p[i].t + 6 { sum += med[hi]; hi += 1 }
                while p[lo].t < p[i].t - 6 { sum -= med[lo]; lo += 1 }
                s[i] = sum / Double(hi - lo)
            }
            alt = s
            fine = (0..<n).map { i in
                let a = max(0, i - 1), b = min(n - 1, i + 1)
                return p[b].t - p[a].t < 8 ? med[a...b].reduce(0, +) / Double(b - a + 1) : med[i]
            }
            var d = [Double](repeating: 0, count: n), v = d, anchor = 0
            for i in 1..<n {
                let step = p[i].distance(to: p[anchor])
                d[i] = d[i - 1]
                if step >= 5 { d[i] = d[anchor] + step; for k in (anchor + 1)..<i { d[k] = d[anchor] + step * (p[k].t - p[anchor].t) / (p[i].t - p[anchor].t) }; anchor = i }
                let real = p[i].distance(to: p[i - 1]) / (p[i].t - p[i - 1].t)
                v[i] = p[i].speed >= 0 ? Double(p[i].speed) : real
            }
            run = d; speed = v
        }

        func pace(_ a: Int, _ b: Int) -> Double { b > a ? (run[b] - run[a]) / max(1, p[b].t - p[a].t) : 0 }
    }

    /// Legs between the turning points of the altitude, ignoring everything smaller than a bump.
    static func turns(_ alt: [Double]) -> [(up: Bool, Int, Int)] {
        var out: [(Bool, Int, Int)] = [], from = 0, lo = 0, hi = 0, dir = 0
        for i in alt.indices {
            if alt[i] < alt[lo] { lo = i }
            if alt[i] > alt[hi] { hi = i }
            if dir <= 0 && alt[i] - alt[lo] >= bump {
                if lo > from { out.append((false, from, lo)) }
                from = lo; dir = 1; hi = i
            } else if dir >= 0 && alt[hi] - alt[i] >= bump {
                if hi > from { out.append((true, from, hi)) }
                from = hi; dir = -1; lo = i
            }
        }
        let last = dir > 0 ? hi : lo
        if dir != 0 && last > from { out.append((dir > 0, from, last)) }
        return out
    }

    /// A leg up can hold several lifts, a walk between them, or only a bump.
    private static func classify(_ t: Track, _ a: Int, _ b: Int, _ pistes: PisteMap?) -> [(Kind, Int, Int)] {
        let gain = t.alt[b] - t.alt[a]
        // Leave out the wait at the bottom and at the top.
        var x = a, y = b
        while x < b && t.alt[x] < t.alt[a] + 3 { x += 1 }
        while y > x && t.alt[y] > t.alt[b] - 3 { y -= 1 }
        guard y > x else { return [(.run, a, b)] }
        let time = max(1, t.p[y].t - t.p[x].t), length = max(1, t.run[y] - t.run[x])
        let straight = t.p[x].distance(to: t.p[y]) / length
        let pace = length / time, rate = (t.alt[y] - t.alt[x]) / time
        if let pistes, pistes.followsLift(Array(t.p[x...y])) { return [(.lift, a, b)] }
        // A signal lost in the cabin leaves one long step.
        let hole = (x..<y).map { t.p[$0 + 1].t - t.p[$0].t }.max() ?? 0
        if gain >= 25 && hole > 45 && rate > 0.35 { return [(.lift, a, b)] }
        if gain >= 25 && pace > 1.4 && rate > 0.3 && straight > 0.8 { return [(.lift, a, b)] }
        if gain >= 60 && rate > 0.5 && pace > 1.4 { return [(.lift, a, b)] }
        if gain >= 40 && pace < 1.8 { return [(.climb, a, b)] }
        return [(.run, a, b)]
    }

    /// Finds stretches of a way down that were ridden in a gondola or cable car.
    private static func ridesDown(_ t: Track, _ a: Int, _ b: Int, _ pistes: PisteMap) -> [(Kind, Int, Int)] {
        for (x, y) in pistes.ridesDown(Array(t.p[a...b])) {
            let (i, j) = (a + x, a + y)
            let v = (i...j).map { t.speed[$0] }.sorted()
            guard v[v.count * 98 / 100] < 13, t.alt[i] - t.alt[j] > 40 else { continue }
            let before = i - a > 3 ? ridesDown(t, a, i, pistes) : [], after = b - j > 3 ? ridesDown(t, j, b, pistes) : []
            return before + [(.lift, i, j)] + after
        }
        return [(.run, a, b)]
    }

    /// Spans of standing around: at least five minutes within a small circle, or a hole in the track that ends nearby.
    static func pauses(_ t: Track) -> [(Int, Int)] {
        let p = t.p
        var out: [(Int, Int)] = [], i = 0
        while i < p.count - 1 {
            var j = i
            while j + 1 < p.count {
                let d = p[j + 1].distance(to: p[i])
                if d < pauseRadius || (p[j + 1].t - p[j].t > pauseTime && p[j + 1].distance(to: p[j]) < p[j + 1].t - p[j].t) { j += 1 } else { break }
            }
            if p[j].t - p[i].t >= pauseTime {
                let next = j + 1
                // The circle also holds the last metres of arriving and the first of leaving.
                while i < j - 1 && t.speed[i] > 1 && p[i + 1].t - p[i].t < 30 { i += 1 }
                while j > i + 1 && t.speed[j] > 1 && p[j].t - p[j - 1].t < 30 { j -= 1 }
                if let l = out.last, p[i].t - p[l.1].t < 90 { out[out.count - 1].1 = j } else { out.append((i, j)) }
                i = next
            } else { i += 1 }
        }
        return out
    }

    /// Cuts the waiting and walking off both ends.
    private static func trim(_ t: Track, _ kind: Kind, _ a: Int, _ b: Int) -> (Int, Int)? {
        var x = a, y = b
        if kind == .run {
            while x < y && t.p[x].distance(to: t.p[a]) < 20 && t.alt[x] > t.alt[a] - 5 { x += 1 }
            while y > x && t.alt[y] < t.alt[b] + 5 && t.speed[y] < 1.7 { y -= 1 }
        } else {
            while x < y && abs(t.alt[x] - t.alt[a]) < 3 { x += 1 }
            while x > a && t.speed[x] > 0.8 && t.p[y].t - t.p[x - 1].t > 0 && t.p[b].distance(to: t.p[x - 1]) > t.p[b].distance(to: t.p[x]) { x -= 1 }
            while y > x && abs(t.alt[y] - t.alt[b]) < 1.5 { y -= 1 }
            y = min(b, y + 1)
        }
        return y > x + 1 ? (x, y) : nil
    }

    private static func measure(_ t: Track, _ kind: Kind, _ x: Int, _ y: Int, leg: (Int, Int)) -> Segment {
        var s = Segment(kind: kind, start: t.p[x].t, end: t.p[y].t)
        s.distance = t.run[y] - t.run[x]
        // Altitudes count over the whole leg, so the first and last metres are not lost.
        let alt = t.fine[leg.0...leg.1]
        s.top = alt.max()!; s.bottom = alt.min()!
        // Up and down with a small dead band, so noise does not add up.
        var ref = t.fine[leg.0]
        for h in alt { if h - ref >= 4 { s.up += h - ref; ref = h } else if ref - h >= 4 { s.down += ref - h; ref = h } }
        let end = t.fine[leg.1]
        if ref > end { s.down += ref - end } else { s.up += end - ref }
        if kind == .lift { s.up = max(0, end - t.fine[leg.0]); s.down = max(0, t.fine[leg.0] - end) }
        for i in (x + 1)...y {
            let dt = t.p[i].t - t.p[i - 1].t
            if t.p[i].speed > 0 { s.maxSpeed = max(s.maxSpeed, Double(t.p[i].speed)) }
            if dt < 30 && t.speed[i] > 0.6 { s.moving += dt }
        }
        // The steepest 50 metres, measured only where the signal was good.
        var i = x, bad = x
        for j in x...y {
            if j > x && (t.p[j].t - t.p[j - 1].t > 6 || t.p[j].acc > 12) { bad = j }
            while t.run[j] - t.run[i] > 50 {
                let step = t.run[j] - t.run[i]
                if step < 80 && i >= bad { s.maxSlope = max(s.maxSlope, atan(abs(t.alt[i] - t.alt[j]) / step) * 180 / .pi) }
                i += 1
            }
        }
        return s
    }

    /// What is happening right now, from the last half minute of a recording.
    public static func now(_ recent: [Point], before: Kind) -> Kind {
        let p = clean(recent)
        guard let last = p.last, let first = p.first(where: { last.t - $0.t <= 30 }), last.t - first.t >= 12 else { return before }
        let dt = last.t - first.t, climb = Double(last.alt - first.alt) / dt, pace = first.distance(to: last) / dt
        if pace < 0.4 {
            let old = p.first { last.t - $0.t <= 180 }!
            return last.t - old.t > 150 && old.distance(to: last) < 40 && abs(old.alt - last.alt) < 8 ? .pause : before
        }
        if climb > 0.12 { return pace > 1.5 || climb > 0.45 ? .lift : .climb }
        if climb < -0.2 || pace > 2.5 { return before == .lift && climb > -0.1 ? .lift : .run }
        // Walking on the flat does not end a break, and is no run before the first one.
        return before
    }

    static func ridge(_ t: Track) -> [Double] {
        let n = 90, lo = t.alt.min()!, hi = t.alt.max()!, length = t.run.last!
        guard hi - lo > 5, length > 100 else { return [] }
        var out: [Double] = [], i = 0
        for k in 0..<n {
            let at = length * Double(k) / Double(n - 1)
            while i < t.run.count - 1 && t.run[i] < at { i += 1 }
            out.append(((t.alt[i] - lo) / (hi - lo) * 1000).rounded() / 1000)
        }
        return out
    }
}
