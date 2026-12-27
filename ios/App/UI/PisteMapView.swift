import FirnCore
import MapKit
import SwiftUI

struct Track: Equatable {
    let dayID: UUID
    let speedTop: Double
    var lines: [RouteLine]

    init(day: Day, points: [Point], speedTop: Double = 0) {
        dayID = day.id
        self.speedTop = speedTop
        lines = RouteLine.make(points: points, segments: day.segments)
    }

    func showing(_ run: Segment?, lifts: Bool) -> Track {
        var result = self
        if let run {
            result.lines = lines.filter { $0.kind == .run && $0.segmentStart == run.start }
        } else if !lifts {
            result.lines = lines.filter { $0.kind != .lift }
        }
        return result
    }
}

/// Keep the same scale across every lap of a day. Distances along the line determine where the colours change.
private let speedStops: [(Double, Double, Double)] = [
    (0.00, 0.69, 0.38), (0.45, 0.87, 0.02), (1.00, 0.86, 0.00), (1.00, 0.48, 0.00), (0.93, 0.10, 0.16),
]

private func speedColor(_ fraction: Double) -> UIColor {
    let f = min(1, max(0, fraction)) * Double(speedStops.count - 1)
    let i = min(speedStops.count - 2, Int(f)), t = f - Double(i), a = speedStops[i], b = speedStops[i + 1]
    return UIColor(red: a.0 + (b.0 - a.0) * t, green: a.1 + (b.1 - a.1) * t, blue: a.2 + (b.2 - a.2) * t, alpha: 1)
}

struct SpeedLegend: View {
    let top: Double
    var body: some View {
        HStack(spacing: 10) {
            Text(Unit.speed(0, 0))
            LinearGradient(colors: speedStops.map { Color(red: $0.0, green: $0.1, blue: $0.2) },
                           startPoint: .leading, endPoint: .trailing).frame(height: 8).clipShape(Capsule())
            Text(Unit.speed(top, 0))
        }
        .font(.archivo(14, 650, relativeTo: .footnote)).lineLimit(1)
        .accessibilityElement(children: .combine).accessibilityLabel(L("Speed") + ", " + Unit.speed(0, 0) + " – " + Unit.speed(top, 0))
    }
}

/// Apple's map with the pistes and lifts on top. The pistes are stored in the app and need no signal.
struct PisteMapView: UIViewRepresentable {
    var tracks: [Track]
    var interactive = true
    var follow = false
    var bottomInset: CGFloat = 0
    var target: MKCoordinateRegion?
    var showPistes = false
    @AppStorage("satellite") private var satellite = false

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> FittingMap {
        let m = FittingMap()
        m.delegate = context.coordinator
        m.isUserInteractionEnabled = interactive
        m.showsCompass = interactive
        m.showsUserLocation = follow
        m.layoutMargins = UIEdgeInsets(top: 8, left: 8, bottom: bottomInset, right: 8)
        // Shown until there is something to fit: the Alps.
        m.region = MKCoordinateRegion(center: .init(latitude: 46.6, longitude: 9.6), span: .init(latitudeDelta: 5, longitudeDelta: 9))
        if follow { m.setUserTrackingMode(.follow, animated: false) }
        return m
    }

    func updateUIView(_ m: FittingMap, context: Context) {
        let c = context.coordinator
        if c.satellite != satellite {
            c.satellite = satellite
            if satellite {
                let config = MKHybridMapConfiguration(elevationStyle: .realistic)
                config.pointOfInterestFilter = .excludingAll
                m.preferredConfiguration = config
            } else {
                let config = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
                config.pointOfInterestFilter = .excludingAll
                m.preferredConfiguration = config
            }
        }
        if c.showPistes != showPistes {
            c.showPistes = showPistes
            c.refreshPistes(m)
        }
        if c.tracks != tracks { c.show(tracks, on: m, fit: !follow && target == nil) }
        if let t = target, c.target?.center.latitude != t.center.latitude || c.target?.center.longitude != t.center.longitude { c.target = t; m.setRegion(t, animated: true) }
    }

    /// A map that waits with fitting until it knows its own size; before that MapKit picks a far too wide view.
    final class FittingMap: MKMapView {
        private var pending: (MKMapRect, UIEdgeInsets)?
        func fit(_ r: MKMapRect, _ e: UIEdgeInsets) { pending = (r, e); setNeedsLayout() }
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let (r, e) = pending, bounds.width > e.left + e.right + 40, bounds.height > e.top + e.bottom + 40 else { return }
            pending = nil
            setVisibleMapRect(r, edgePadding: e, animated: false)
        }
    }

    final class PisteAreas: MKMultiPolygon { var grade = 0 }
    final class PisteLines: MKMultiPolyline { var kind = PisteMap.Line.run; var grade = 0 }
    final class TrackLine: MKPolyline {
        var kind = Kind.pause
        var colors: [UIColor] = []
        var isEdge = false
    }
    final class PisteLabel: NSObject, MKAnnotation {
        let coordinate: CLLocationCoordinate2D; let name: String; let color: UIColor
        init(_ c: CLLocationCoordinate2D, _ n: String, _ k: UIColor) { coordinate = c; name = n; color = k }
    }

    @MainActor final class Coordinator: NSObject, MKMapViewDelegate {
        var satellite: Bool?
        var showPistes = false
        var tracks: [Track] = []
        var target: MKCoordinateRegion?
        private var lines: [TrackLine] = []
        private var pistes: [PisteLines] = []
        private var slopes: [PisteAreas] = []
        private var labels: [PisteLabel] = []
        private var loaded: MKMapRect?
        private var loadedZoom = 0.0
        private var job: Task<Void, Never>?

        func show(_ t: [Track], on m: FittingMap, fit: Bool) {
            let first = tracks.first?.dayID != t.first?.dayID || t.count == 1
            tracks = t
            m.removeOverlays(lines)
            lines = []
            // Lay the lifts underneath the descents. Draw the edges together to avoid seams at crossings.
            for isRun in [false, true] {
                for edge in [true, false] {
                    for track in t {
                        for line in track.lines where (line.kind == .run) == isRun {
                            let coords = line.points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
                            let p = TrackLine(coordinates: coords, count: coords.count)
                            p.kind = line.kind
                            p.isEdge = edge
                            if !edge, isRun, track.speedTop > 0 {
                                p.colors = line.points.map { speedColor(Double($0.speed) / track.speedTop) }
                            }
                            lines.append(p)
                        }
                    }
                }
            }
            m.addOverlays(lines, level: .aboveLabels)
            // With many days the newest one is shown; all together would span half the Alps.
            let newest = (t.first?.lines ?? []).flatMap { $0.points }.map { MKMapPoint(CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon)) }
            if fit && first, let a = newest.first {
                var r = MKMapRect(origin: a, size: .init(width: 0, height: 0))
                for p in newest { r = r.union(MKMapRect(origin: p, size: .init(width: 0, height: 0))) }
                m.fit(r, m.isUserInteractionEnabled ? UIEdgeInsets(top: 60, left: 36, bottom: 50, right: 36) : UIEdgeInsets(top: 26, left: 26, bottom: 26, right: 26))
            }
        }

        func mapView(_ m: MKMapView, regionDidChangeAnimated animated: Bool) { load(m); resize(m) }

        /// Thin lines from afar, wide ones close up. In steps, so scrolling costs nothing.
        private var step = 1
        private func resize(_ m: MKMapView) {
            let s = m.region.span.latitudeDelta, now = s < 0.025 ? 0 : s < 0.09 ? 1 : 2
            guard now != step else { return }
            step = now
            for o in m.overlays { if let r = m.renderer(for: o) { style(r, o); r.setNeedsDisplay() } }
        }

        private func style(_ r: MKOverlayRenderer, _ o: MKOverlay) {
            if let p = o as? PisteLines, let r = r as? MKMultiPolylineRenderer {
                let free = p.kind == .tour || p.grade >= 5
                r.lineWidth = [2.6, 1.7, 1.0][step] * (p.kind == .lift || free ? 0.65 : 1)
                r.strokeColor = p.kind == .lift ? UIColor(Color(light: 0x132A52, dark: 0xE8EEF8)).withAlphaComponent(0.85) : p.kind == .tour ? UIColor(Color(hex: 0xA56BD6)) : Grade.ui(p.grade).withAlphaComponent(0.85)
                r.lineDashPattern = free ? [4, 5] : nil
            }
            if let p = o as? TrackLine, let r = r as? MKPolylineRenderer {
                let w: CGFloat = [6.8, 5.4, 3.8][step]
                r.lineWidth = (p.kind == .run ? w : p.kind == .lift ? w * 0.44 : w * 0.7) + (p.isEdge ? 2.4 : 0)
                if p.kind == .lift {
                    r.lineDashPattern = [7, 6]
                    r.strokeColor = p.isEdge ? .white : UIColor(Ink.navy)
                } else if p.isEdge {
                    r.strokeColor = UIColor(Ink.navy).withAlphaComponent(0.86)
                } else if p.colors.isEmpty {
                    r.strokeColor = UIColor(Color(hex: p.kind == .climb ? 0x28DAD4 : 0xFFD21F))
                }
            }
        }

        func refreshPistes(_ m: MKMapView) {
            job?.cancel()
            m.removeOverlays(pistes)
            m.removeOverlays(slopes)
            m.removeAnnotations(labels)
            pistes = []; slopes = []; labels = []; loaded = nil
            if showPistes { load(m) }
        }

        func mapViewDidFinishLoadingMap(_ m: MKMapView) { load(m) }

        private func load(_ m: MKMapView) {
            guard showPistes else { return }
            let span = m.region.span.latitudeDelta, r = m.visibleMapRect
            guard span > 0 && span < 0.35 else {
                if loaded != nil { refreshPistes(m) }
                return
            }
            if let l = loaded, l.contains(r), loadedZoom / span < 1.8, span / loadedZoom < 1.8 { return }
            let big = r.insetBy(dx: -r.width * 0.5, dy: -r.height * 0.5)
            loaded = big; loadedZoom = span
            let sw = MKMapPoint(x: big.minX, y: big.maxY).coordinate, ne = MKMapPoint(x: big.maxX, y: big.minY).coordinate
            job?.cancel()
            job = Task { [weak self, weak m] in
                guard let map = await Pistes.task.value else { return }
                let (groups, areas, names) = await Task.detached { () -> ([(PisteMap.Line, Int, [MKPolyline])], [Int: [MKPolygon]], [(CLLocationCoordinate2D, String, PisteMap.Line, Int)]) in
                    var g: [Int: [MKPolyline]] = [:], areas: [Int: [MKPolygon]] = [:], names: [(CLLocationCoordinate2D, String, PisteMap.Line, Int)] = [], used = Set<String>()
                    for i in map.lines(west: sw.longitude, south: sw.latitude, east: ne.longitude, north: ne.latitude) {
                        let f = map.features[i]
                        // Off-piste routes and tours only close up; from afar they look like pistes nobody can find.
                        if (f.kind == .tour || f.kind == .run && f.grade >= 5) && span > 0.09 || f.isArea && span > 0.09 { continue }
                        let c = map.coordinates(i).map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
                        if f.isArea { areas[f.grade, default: []].append(MKPolygon(coordinates: c, count: c.count)); continue }
                        g[Int(f.kind.rawValue) * 16 + (f.kind == .run ? f.grade : 0), default: []].append(MKPolyline(coordinates: c, count: c.count))
                        if span < 0.035, f.kind != .tour, !f.name.isEmpty, names.count < 90, used.insert(f.name).inserted { names.append((c[c.count / 2], f.name, f.kind, f.grade)) }
                    }
                    return (g.sorted { $0.key < $1.key }.map { (PisteMap.Line(rawValue: UInt8($0.key / 16))!, $0.key % 16, $0.value) }, areas, names)
                }.value
                guard !Task.isCancelled, let self, let m else { return }
                m.removeOverlays(self.pistes); m.removeOverlays(self.slopes); m.removeAnnotations(self.labels)
                self.slopes = areas.map { let p = PisteAreas($0.value); p.grade = $0.key; return p }
                m.addOverlays(self.slopes, level: .aboveRoads)
                self.pistes = groups.map { let p = PisteLines($0.2); p.kind = $0.0; p.grade = $0.1; return p }
                self.labels = names.map { PisteLabel($0.0, $0.1, $0.2 == .lift ? UIColor(Ink.navy) : Grade.ui($0.3)) }
                m.addOverlays(self.pistes, level: .aboveRoads); m.addAnnotations(self.labels)
            }
        }

        func mapView(_ m: MKMapView, rendererFor o: MKOverlay) -> MKOverlayRenderer {
            if let p = o as? PisteAreas { let r = MKMultiPolygonRenderer(multiPolygon: p); r.fillColor = Grade.ui(p.grade).withAlphaComponent(0.22); return r }
            if let p = o as? PisteLines { let r = MKMultiPolylineRenderer(multiPolyline: p); style(r, p); return r }
            if let p = o as? TrackLine {
                let r: MKPolylineRenderer
                if p.colors.isEmpty {
                    r = MKPolylineRenderer(polyline: p)
                } else {
                    let gradient = MKGradientPolylineRenderer(polyline: p)
                    gradient.setColors(p.colors, locations: p.locations(at: IndexSet(0..<p.pointCount)))
                    r = gradient
                }
                r.lineCap = .round
                r.lineJoin = .round
                style(r, p)
                return r
            }
            return MKOverlayRenderer(overlay: o)
        }

        func mapView(_ m: MKMapView, viewFor a: MKAnnotation) -> MKAnnotationView? {
            guard let a = a as? PisteLabel else { return nil }
            let v = m.dequeueReusableAnnotationView(withIdentifier: "piste") ?? MKAnnotationView(annotation: a, reuseIdentifier: "piste")
            v.annotation = a
            v.subviews.forEach { $0.removeFromSuperview() }
            let l = UILabel()
            l.text = " \(a.name) "; l.font = .systemFont(ofSize: 11, weight: .semibold); l.textColor = .white; l.backgroundColor = a.color
            l.layer.cornerRadius = 4; l.layer.masksToBounds = true
            l.sizeToFit(); l.frame.size.width = min(150, l.frame.width); l.frame.size.height += 3
            v.frame = l.bounds; v.addSubview(l)
            v.displayPriority = .defaultLow; v.collisionMode = .rectangle
            return v
        }
    }
}

struct RoundButton: View {
    let icon: String
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 18, weight: .bold)).frame(width: 48, height: 48).background(Ink.card, in: Circle()).foregroundStyle(Ink.text) }
            .accessibilityLabel(label)
    }
}

/// Every day on one map, and the pistes of any ski area in the Alps.
struct MapScreen: View {
    @Environment(Store.self) private var store
    @AppStorage("satellite") private var satellite = false
    @State private var tracks: [Track] = []
    @State private var season: Int?
    @State private var showsDays = true
    @State private var showPistes = true
    @State private var searching = false
    @State private var target: MKCoordinateRegion?

    private var seasons: [Int] { Array(Set(store.days.map(\.season))).sorted(by: >) }

    var body: some View {
        PisteMapView(tracks: tracks, target: target, showPistes: showPistes).ignoresSafeArea(edges: .top)
            .overlay(alignment: .top) {
                HStack(spacing: 10) {
                    Button { searching = true } label: {
                        Label(L("Find a ski area"), systemImage: "magnifyingglass").font(.archivo(16, 650)).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16).frame(height: 48).background(Ink.card, in: Capsule())
                    }
                    Menu {
                        Toggle(L("Pistes and lifts"), isOn: $showPistes)
                        Toggle(L("Show my days"), isOn: $showsDays)
                        Picker(L("Season"), selection: $season) { Text(L("All seasons")).tag(Int?.none); ForEach(seasons, id: \.self) { Text(seasonName($0)).tag(Int?.some($0)) } }
                        Toggle(L("Satellite"), isOn: $satellite)
                    } label: { Image(systemName: "square.3.layers.3d").font(.system(size: 18, weight: .bold)).frame(width: 48, height: 48).background(Ink.card, in: Circle()) }
                    .accessibilityLabel(L("Layers"))
                }
                .foregroundStyle(Ink.text).padding(16)
            }
            .sheet(isPresented: $searching) { AreaSearch { a in
                target = MKCoordinateRegion(center: .init(latitude: (a.south + a.north) / 2, longitude: (a.west + a.east) / 2),
                                            span: .init(latitudeDelta: max(0.02, (a.north - a.south) * 1.2), longitudeDelta: max(0.02, (a.east - a.west) * 1.2)))
            } }
            .task(id: "\(store.days.count)-\(season ?? 0)-\(showsDays)") {
                guard showsDays else { tracks = []; return }
                var out: [Track] = []
                for d in store.days where season == nil || d.season == season {
                    // Every third point is plenty at this scale.
                    let p = await store.usedPoints(d)
                    out.append(Track(day: d, points: stride(from: 0, to: p.count, by: 3).map { p[$0] }))
                    if Task.isCancelled { return }
                }
                tracks = out
            }
    }
}

struct AreaSearch: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Store.self) private var store
    let pick: (PisteMap.Area) -> Void
    @State private var text = ""

    var body: some View {
        let all = (store.pistes?.areas ?? []).sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        NavigationStack {
            List(text.isEmpty ? all : all.filter { $0.name.localizedStandardContains(text) }, id: \.name) { a in Button(a.name) { pick(a); dismiss() }.foregroundStyle(Ink.text) }
                .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: L("Name of the ski area"))
                .navigationTitle(L("Ski areas")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } } }
        }
    }
}
