import FirnCore
import MapKit
import SwiftUI

/// Plays a day back as a flight along its track.
struct ReplayView: View {
    @Environment(\.dismiss) private var dismiss
    let day: Day
    let points: [Point]
    @State private var path: ReplayPath?
    @State private var at = 0.0
    @State private var playing = true
    @State private var rate = 30.0

    var body: some View {
        ZStack {
            if let path {
                ReplayMap(path: path, at: at).ignoresSafeArea()
                VStack(spacing: 0) {
                    HStack { RoundButton(icon: "xmark", label: L("Close")) { dismiss() }; Spacer() }.padding(16)
                    Spacer()
                    controls(path)
                }
            } else { Ink.page.ignoresSafeArea(); ProgressView() }
        }
        .task {
            let d = day, p = points
            let made = await Task.detached { ReplayPath(d, p) }.value
            path = made
            var last = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                let now = Date(), dt = min(0.2, now.timeIntervalSince(last)); last = now
                if playing { at = min(made.length, at + dt * rate); if at >= made.length { playing = false } }
            }
        }
        .statusBarHidden()
    }

    private func controls(_ path: ReplayPath) -> some View {
        let p = path.point(at), k = path.kind(at)
        return VStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(Unit.speed(Double(max(0, p.speed)), 0)).font(.archivo(34, 850, width: 80, scales: false)).monospacedDigit()
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(k.map(\.title) ?? L("Break")).font(.archivo(16, 750)).lineLimit(1)
                    Text("\(Unit.height(Double(p.alt)))  \(Unit.clock(p.t, day.timeZone))").font(.archivo(14, 500)).foregroundStyle(Ink.quiet).monospacedDigit()
                }
            }
            Slider(value: $at, in: 0...max(1, path.length)).accessibilityLabel(L("Position"))
            HStack {
                Button { if at >= path.length { at = 0 }; playing.toggle() } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 24, weight: .bold)).frame(width: 64, height: 52).background(Ink.red, in: Capsule()).foregroundStyle(.white)
                }
                .accessibilityLabel(playing ? L("Pause") : L("Play"))
                Spacer()
                Picker(L("Speed"), selection: $rate) { ForEach([10.0, 30, 90], id: \.self) { Text("\(Int($0))×").tag($0) } }.pickerStyle(.segmented).frame(width: 190)
            }
        }
        .padding(18).background(Ink.card, in: RoundedRectangle(cornerRadius: 24)).padding(12)
        .foregroundStyle(Ink.text)
    }
}

/// The track on a clock of its own: standing around is skipped, and lifts pass four times as fast as runs.
struct ReplayPath: Sendable {
    let points: [Point]
    let clock: [Double]
    let segments: [Segment]
    let run: [Double]
    var length: Double { clock.last ?? 0 }

    init(_ day: Day, _ p: [Point]) {
        segments = day.segments.filter { $0.kind != .pause }
        var keep: [Point] = [], c: [Double] = [], r: [Double] = [], i = 0
        for q in p {
            while i < segments.count && segments[i].end < q.t { i += 1 }
            let kind = i < segments.count && segments[i].start <= q.t ? segments[i].kind : .pause
            guard let l = keep.last else { keep.append(q); c.append(0); r.append(0); continue }
            let d = q.distance(to: l), dt = q.t - l.t
            // Points closer than the noise of GPS would only make the camera tremble.
            if d < 4 { continue }
            keep.append(q); r.append(r.last! + d)
            c.append(c.last! + (kind == .run ? min(dt, 6) : kind == .pause ? min(dt, 3) : min(dt, 20) / 4))
        }
        points = keep; clock = c; run = r
    }

    private func index(_ t: Double) -> Int {
        var a = 0, b = max(0, clock.count - 1)
        while b - a > 1 { let m = (a + b) / 2; if clock[m] <= t { a = m } else { b = m } }
        return a
    }

    func point(_ t: Double) -> Point {
        guard points.count > 1 else { return points.first ?? Point(t: day0, lat: 46.6, lon: 9.6, alt: 0, speed: 0, acc: 0, vacc: 0) }
        let i = index(t), a = points[i], b = points[i + 1], f = max(0, min(1, (t - clock[i]) / max(0.001, clock[i + 1] - clock[i])))
        var p = a
        p.t += (b.t - a.t) * f; p.lat += (b.lat - a.lat) * f; p.lon += (b.lon - a.lon) * f; p.alt += (b.alt - a.alt) * Float(f)
        return p
    }

    private var day0: Double { 0 }

    /// How much of the line has been travelled, 0 to 1.
    func share(_ t: Double) -> Double {
        guard points.count > 1, let all = run.last, all > 0 else { return 0 }
        let i = index(t), f = max(0, min(1, (t - clock[i]) / max(0.001, clock[i + 1] - clock[i])))
        return (run[i] + (run[i + 1] - run[i]) * f) / all
    }

    func kind(_ t: Double) -> Segment? { let x = point(t).t; return segments.first { $0.start <= x && $0.end >= x } }
}

struct ReplayMap: UIViewRepresentable {
    let path: ReplayPath
    let at: Double

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MKMapView {
        let m = MKMapView(), c = context.coordinator
        m.delegate = c
        m.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        m.isPitchEnabled = true; m.showsCompass = false
        m.layoutMargins.bottom = 190
        let line = MKPolyline(coordinates: path.points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }, count: path.points.count)
        c.dot.coordinate = c.place(path.point(at))
        m.addOverlay(line, level: .aboveLabels)
        m.addAnnotation(c.dot)
        return m
    }

    func updateUIView(_ m: MKMapView, context: Context) {
        let c = context.coordinator, here = path.point(at), ahead = path.point(at + 9), jumped = abs(at - c.at) > 12
        c.at = at
        c.dot.coordinate = c.place(here)
        if let r = c.line { r.strokeEnd = path.share(at); r.setNeedsDisplay() }
        if here.distance(to: ahead) > 15 {
            let dx = (ahead.lon - here.lon) * cos(here.lat * .pi / 180), dy = ahead.lat - here.lat
            var turn = atan2(dx, dy) * 180 / .pi - c.heading
            while turn > 180 { turn -= 360 }; while turn < -180 { turn += 360 }
            // The camera swings round slowly; following every turn would make anyone dizzy.
            c.heading += turn * (jumped || !c.started ? 1 : 0.02)
        }
        let to = c.place(here)
        if jumped || !c.started { c.center = to } else {
            c.center.latitude += (to.latitude - c.center.latitude) * 0.12; c.center.longitude += (to.longitude - c.center.longitude) * 0.12
        }
        c.started = true
        m.camera = MKMapCamera(lookingAtCenter: c.center, fromDistance: 1900, pitch: 62, heading: (c.heading + 360).truncatingRemainder(dividingBy: 360))
    }

    @MainActor final class Coordinator: NSObject, MKMapViewDelegate {
        let dot = MKPointAnnotation()
        var line: MKPolylineRenderer?
        var center = CLLocationCoordinate2D(latitude: 46.6, longitude: 9.6)
        var heading = 0.0
        var at = 0.0
        var started = false

        func place(_ p: Point) -> CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon) }

        func mapView(_ m: MKMapView, rendererFor o: MKOverlay) -> MKOverlayRenderer {
            guard let p = o as? MKPolyline else { return MKOverlayRenderer(overlay: o) }
            let r = MKPolylineRenderer(polyline: p)
            r.strokeColor = UIColor(Ink.sun); r.lineWidth = 5; r.lineCap = .round; r.lineJoin = .round; r.strokeEnd = 0
            line = r
            return r
        }

        func mapView(_ m: MKMapView, viewFor a: MKAnnotation) -> MKAnnotationView? {
            guard a === dot else { return nil }
            let v = MKAnnotationView(annotation: a, reuseIdentifier: nil)
            v.frame = CGRect(x: 0, y: 0, width: 24, height: 24)
            v.backgroundColor = UIColor(Ink.red); v.layer.cornerRadius = 12; v.layer.borderWidth = 4; v.layer.borderColor = UIColor.white.cgColor
            v.displayPriority = .required
            return v
        }
    }
}
