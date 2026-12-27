import FirnCore
import SwiftUI

/// The flat colours of one poster.
struct Palette {
    let sky, sun, far, slope, near: Color
    /// Text on the sky, and on the ground.
    let onSky, onNear: Color

    static let morning = Palette(sky: Ink.sun, sun: Ink.red, far: Ink.blue, slope: .white, near: Ink.navy, onSky: Ink.navy, onNear: .white)
    static let noon = Palette(sky: Color(hex: 0x9ED2EC), sun: Ink.sun, far: Ink.blue, slope: .white, near: Ink.navy, onSky: Ink.navy, onNear: .white)
    static let evening = Palette(sky: Color(hex: 0xD63D22), sun: Ink.sun, far: Ink.navy, slope: .white, near: Color(hex: 0x255C9E), onSky: .white, onNear: .white)
    static let night = Palette(sky: Ink.navy, sun: Ink.sun, far: Color(hex: 0x255C9E), slope: Color(hex: 0xDCE8F6), near: Color(hex: 0x0A1730), onSky: .white, onNear: .white)
    static let glow = Palette(sky: Color(hex: 0xF7B7A3), sun: .white, far: Color(hex: 0x8E3B5E), slope: .white, near: Ink.navy, onSky: Ink.navy, onNear: .white)

    static func now(_ date: Date = Date()) -> Palette {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<11: morning
        case 11..<15: noon
        case 15..<18: evening
        default: night
        }
    }

    static func of(_ day: Day) -> Palette { [morning, evening, noon, glow][abs(day.seed) % 4] }
}

/// Mountains whose far ridge is the altitude of a day: every climb a flank, every run a descent.
struct Mountains: View {
    let palette: Palette
    var ridge: [Double] = []
    var seed = 0
    /// Where the sky ends for the highest peak, as a share of the height.
    var horizon = 0.44
    /// Where the ridge ends and the snow begins. Text on the ground is safe from a tenth below this.
    var foot = 0.68

    private static let plain: [Double] = [0.15, 0.62, 0.38, 1, 0.45, 0.72, 0.2]

    /// The ridge with only its real peaks and valleys left.
    static func corners(_ r: [Double]) -> [CGPoint] {
        guard r.count > 8 else { return plain.enumerated().map { CGPoint(x: Double($0.offset) / Double(plain.count - 1), y: $0.element) } }
        let p = r.enumerated().map { CGPoint(x: Double($0.offset) / Double(r.count - 1), y: $0.element) }
        // A day of many laps would become a row of needles, so it keeps only its larger shapes.
        for limit in stride(from: 0.13, through: 0.6, by: 0.05) {
            var keep: Set<Int> = [0, p.count - 1], stack = [(0, p.count - 1)]
            while let (a, b) = stack.popLast() {
                var best = limit, at = -1
                for i in (a + 1)..<max(a + 1, b) {
                    let t = (p[i].x - p[a].x) / (p[b].x - p[a].x), d = abs(p[i].y - (p[a].y + (p[b].y - p[a].y) * t))
                    if d > best { best = d; at = i }
                }
                if at > 0 { keep.insert(at); stack += [(a, at), (at, b)] }
            }
            if keep.count <= 10 { return keep.sorted().map { p[$0] } }
        }
        // Even laps on one lift: every sixth part of the day at its highest and lowest.
        return stride(from: 0, to: p.count, by: 15).flatMap { k -> [CGPoint] in
            let part = p[k..<min(p.count, k + 15)]
            return [part.min { $0.y < $1.y }!, part.max { $0.y < $1.y }!].sorted { $0.x < $1.x }
        }
    }

    var body: some View {
        Canvas { g, size in
            let w = size.width, h = size.height
            let c = Self.corners(ridge), peak = c.max { $0.y < $1.y }!
            let top = h * horizon, foot = h * self.foot
            func at(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * w, y: foot - (foot - top) * (0.12 + 0.88 * p.y)) }
            // The sun stands on the emptier side of the sky.
            let r = min(w * 0.14, h * 0.17), side = peak.x > 0.5 ? 0.24 : 0.76
            g.fill(Path(ellipseIn: CGRect(x: w * side - r, y: top - r * 0.7, width: 2 * r, height: 2 * r)), with: .color(palette.sun))
            var far = Path()
            far.move(to: CGPoint(x: 0, y: h))
            for p in c { far.addLine(to: at(p)) }
            far.addLine(to: CGPoint(x: w, y: h)); far.closeSubpath()
            g.fill(far, with: .color(palette.far))
            for i in 1..<max(1, c.count - 1) where c[i].y > 0.55 && c[i].y > c[i - 1].y && c[i].y > c[i + 1].y {
                let p = at(c[i]), a = at(c[i - 1]), b = at(c[i + 1])
                let drop = min((foot - top) * 0.34, min(a.y - p.y, b.y - p.y) * 0.75)
                guard drop > 6 else { continue }
                let l = CGPoint(x: p.x + (a.x - p.x) * drop / (a.y - p.y), y: p.y + drop), q = CGPoint(x: p.x + (b.x - p.x) * drop / (b.y - p.y), y: p.y + drop)
                var cap = Path()
                cap.addLines([p, l, CGPoint(x: l.x + (q.x - l.x) * 0.3, y: p.y + drop * 0.72), CGPoint(x: l.x + (q.x - l.x) * 0.48, y: p.y + drop * 1.12),
                              CGPoint(x: l.x + (q.x - l.x) * 0.7, y: p.y + drop * 0.68), q])
                cap.closeSubpath()
                g.fill(cap, with: .color(.white))
            }
            let flip = seed % 2 == 0, tip = 0.38 + Double(abs(seed) % 5) * 0.06
            func ground(_ left: Double, _ mid: Double, _ right: Double, _ x: Double, _ color: Color) {
                var p = Path()
                p.addLines([CGPoint(x: 0, y: h * (flip ? right : left)), CGPoint(x: w * (flip ? 1 - x : x), y: h * mid), CGPoint(x: w, y: h * (flip ? left : right)), CGPoint(x: w, y: h), CGPoint(x: 0, y: h)])
                p.closeSubpath()
                g.fill(p, with: .color(color))
            }
            let base = foot / h
            ground(base - 0.02, base - 0.13, base + 0.03, tip, palette.slope)
            ground(base + 0.09, base - 0.03, base + 0.05, tip + 0.16, palette.near)
        }
        .background(palette.sky)
        .accessibilityHidden(true)
    }
}

/// A day as a poster to look at or to share.
struct DayPoster: View {
    let day: Day
    var size: CGFloat = 1

    var body: some View {
        let p = Palette.of(day), t = day.totals
        ZStack(alignment: .topLeading) {
            Mountains(palette: p, ridge: day.ridge, seed: day.seed)
            VStack(alignment: .leading, spacing: 0) {
                Text(Unit.number(Unit.heightValue(t.descent)))
                    .font(.poster(86 * size)).tracking(-2.5 * size).lineLimit(1).minimumScaleFactor(0.6)
                Text(Unit.imperial ? L("feet down") : L("metres down")).font(.archivo(23 * size, 800, width: 84, scales: false))
                Text(day.name).font(.archivo(15 * size, 700, scales: false)).lineLimit(2).padding(.top, 8 * size)
                Text(day.dateText()).font(.archivo(15 * size, 500, scales: false))
                Spacer(minLength: 0)
                Grid(alignment: .leading, horizontalSpacing: 22 * size, verticalSpacing: 12 * size) {
                    GridRow {
                        cell(Unit.speed(t.maxSpeed), L("top speed")); cell("\(t.runs)", L("runs"))
                    }
                    GridRow {
                        cell(Unit.distance(t.skiDistance), L("on skis")); cell(Unit.time(t.skiTime), L("skiing"))
                    }
                }
                .foregroundStyle(p.onNear)
            }
            .foregroundStyle(p.onSky)
            .padding(24 * size)
        }
        .accessibilityElement(children: .combine)
    }

    private func cell(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v).font(.archivo(27 * size, 850, width: 80, scales: false)).lineLimit(1).minimumScaleFactor(0.7)
            Text(l).font(.archivo(13 * size, 600, scales: false))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
