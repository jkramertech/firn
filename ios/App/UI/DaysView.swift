import Charts
import FirnCore
import SwiftUI

struct DaysView: View {
    @Environment(Store.self) private var store
    @State private var picking = false
    @State private var result: Store.ImportResult?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    Text(L("Your days")).font(.poster(50)).tracking(-1)
                    if store.days.isEmpty { empty }
                    ForEach(seasons, id: \.0) { y, days in
                        HStack(alignment: .firstTextBaseline) {
                            Heading(L("Season %@", seasonName(y)))
                            Spacer()
                            Text(days.count == 1 ? L("1 day") : L("%d days", days.count)).foregroundStyle(Ink.quiet)
                        }
                        .padding(.top, 10)
                        ForEach(days) { d in NavigationLink(value: d.id) { DayCard(day: d) }.buttonStyle(.plain) }
                    }
                }
                .padding(20)
            }
            .background(Ink.page).calmTop()
            .navigationDestination(for: UUID.self) { DayView(id: $0) }
            .toolbar(.hidden, for: .navigationBar)
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: importTypes, allowsMultipleSelection: true) { r in
            if case .success(let u) = r { Task { result = await store.importFiles(u) } }
        }
        .importResult($result)
    }

    private var seasons: [(Int, [Day])] { Dictionary(grouping: store.days, by: \.season).sorted { $0.key > $1.key }.map { ($0.key, $0.value.sorted { $0.start > $1.start }) } }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("No ski days yet. Record one, or bring your history from Ski Tracks: there, choose Settings, Tools, Backup, then import the Backup.zip here."))
            Button(L("Import from Ski Tracks")) { picking = true }.font(.archivo(16, 750))
        }
        .panel()
    }
}

struct DayCard: View {
    let day: Day

    var body: some View {
        let p = Palette.of(day), t = day.totals
        ZStack(alignment: .topLeading) {
            Mountains(palette: p, ridge: day.ridge, seed: day.seed, horizon: 0.42, foot: 0.7)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(day.name).font(.archivo(20, 850, width: 86, relativeTo: .title3)).lineLimit(1)
                    Spacer(minLength: 10)
                    Text(day.dateText(false)).font(.archivo(15, 650, relativeTo: .subheadline)).lineLimit(1)
                }
                Spacer()
                HStack(spacing: 16) {
                    Text(Unit.height(t.descent)); Text(t.runs == 1 ? L("1 run") : L("%d runs", t.runs)); Text(Unit.speed(t.maxSpeed, 0))
                }
                .font(.archivo(16, 750, width: 92, relativeTo: .subheadline)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(p.onNear)
            }
            .foregroundStyle(p.onSky).padding(16)
        }
        .frame(height: 176)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}

struct DayView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var points: [Point] = []
    @State private var segment: Segment?
    @State private var full = false
    @State private var replay = false
    @State private var editing = false
    @State private var trimming = false
    @State private var deleting = false
    @State private var shared: Shared?

    private var day: Day? { store.days.first { $0.id == id } }

    var body: some View {
        ScrollView {
            if let day {
                VStack(spacing: 14) {
                    DayPoster(day: day).frame(height: 540).clipShape(RoundedRectangle(cornerRadius: 22))
                    if !day.note.isEmpty { Text(day.note).panel() }
                    map(day)
                    ProfileChart(day: day, points: points)
                    stats(day)
                    TimeSplit(totals: day.totals)
                    if !day.segments.isEmpty {
                        VStack(alignment: .leading, spacing: 6) { Heading(L("Runs and lifts")); SegmentList(day: day) { segment = $0 } }.panel()
                    }
                    if let o = day.original {
                        StatBlock(title: L("In %@", o.source), stats: [
                            Stat(L("top speed"), Unit.speed(o.maxSpeed)), Stat(L("runs"), "\(o.runs)"),
                            Stat(L("downhill"), Unit.height(o.descent)), Stat(L("whole distance"), Unit.distance(o.distance)),
                        ])
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 30)
            }
        }
        .background(Ink.page)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let day {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(L("Share poster"), systemImage: "photo") { sharePoster(day) }
                        Button(L("Export as GPX"), systemImage: "point.topleft.down.to.point.bottomright.curvepath") { shareGPX(day) }
                        Divider()
                        Button(L("Name and note"), systemImage: "pencil") { editing = true }
                        Button(L("Trim start and end"), systemImage: "scissors") { trimming = true }
                        Divider()
                        Button(L("Delete day"), systemImage: "trash", role: .destructive) { deleting = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel(L("More")).accessibilityIdentifier("day.menu")
                }
            }
        }
        .task(id: day.map { "\($0.start)-\($0.end)" }) { if let day { points = await store.usedPoints(day) } }
        .sheet(item: $segment) { s in if let day { SegmentView(day: day, segment: s, points: points) } }
        .sheet(item: $shared) { ShareSheet(items: $0.items) }
        .sheet(isPresented: $editing) { if let day { EditView(day: day) } }
        .sheet(isPresented: $trimming) { if let day { TrimView(day: day) } }
        .fullScreenCover(isPresented: $full) { if let day { FullMap(day: day, track: Track(day: day, points: points, speedTop: day.totals.maxSpeed)) } }
        .fullScreenCover(isPresented: $replay) { if let day { ReplayView(day: day, points: points) } }
        .confirmationDialog(L("Delete this day?"), isPresented: $deleting, titleVisibility: .visible) {
            Button(L("Delete day"), role: .destructive) { if let day { dismiss(); store.delete(day) } }
        }
    }

    private func map(_ day: Day) -> some View {
        VStack(spacing: 0) {
            PisteMapView(tracks: points.isEmpty ? [] : [Track(day: day, points: points, speedTop: day.totals.maxSpeed)], interactive: false).frame(height: 280)
                .overlay { Color.clear.contentShape(Rectangle()).onTapGesture { full = true } }
                .accessibilityLabel(L("Map of the day")).accessibilityAddTraits(.isButton)
            HStack(spacing: 0) {
                Button { full = true } label: { Label(L("Open map"), systemImage: "map").frame(maxWidth: .infinity).frame(height: 52) }.accessibilityIdentifier("day.map")
                Divider().frame(height: 26)
                Button { replay = true } label: { Label(L("Replay"), systemImage: "play.fill").frame(maxWidth: .infinity).frame(height: 52) }
                    .disabled(points.count < 10).accessibilityIdentifier("day.replay")
            }
            .font(.archivo(16, 700))
        }
        .background(Ink.card).clipShape(RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder private func stats(_ day: Day) -> some View {
        let t = day.totals, runs = day.segments.filter { $0.kind == .run }
        StatBlock(title: L("Speed"), stats: [
            Stat(L("top speed"), Unit.speed(t.maxSpeed)), Stat(L("average on runs"), Unit.speed(t.averageSpeed)),
        ])
        StatBlock(title: L("Downhill"), stats: [
            Stat(L("vertical"), Unit.height(t.descent)), Stat(L("on skis"), Unit.distance(t.skiDistance)),
            Stat(L("longest run"), Unit.distance(t.longestRun)), Stat(L("biggest descent"), Unit.height(t.biggestDrop)),
            Stat(L("average run"), Unit.distance(runs.isEmpty ? 0 : t.skiDistance / Double(runs.count))), Stat(L("steepest"), "\(Unit.number(t.maxSlope))°"),
        ])
        if t.climbs > 0 {
            StatBlock(title: L("Climbing"), stats: [
                Stat(L("climbed"), Unit.height(t.climbAscent)), Stat(L("distance"), Unit.distance(t.climbDistance)),
                Stat(L("time"), Unit.time(t.climbTime)), Stat(L("altitude per hour"), Unit.height(t.climbTime > 0 ? t.climbAscent / t.climbTime * 3600 : 0)),
            ])
        }
        StatBlock(title: L("Lifts and altitude"), stats: [
            Stat(L("lifts"), "\(t.lifts)"), Stat(L("uphill by lift"), Unit.height(t.liftAscent)),
            Stat(L("highest point"), Unit.height(t.top)), Stat(L("lowest point"), Unit.height(t.bottom)),
            Stat(L("on lifts"), Unit.distance(t.liftDistance)), Stat(L("whole distance"), Unit.distance(t.distance)),
            Stat(L("first tracks"), Unit.clock(runs.first?.start ?? day.start, day.timeZone)), Stat(L("last run ended"), Unit.clock(runs.last?.end ?? day.end, day.timeZone)),
        ])
    }

    private func sharePoster(_ day: Day) {
        let r = ImageRenderer(content: DayPoster(day: day).frame(width: 360, height: 640).environment(\.colorScheme, .light))
        r.scale = 3
        if let i = r.uiImage { shared = Shared(items: [i]) }
    }

    private func shareGPX(_ day: Day) {
        let title = "\(day.name) \(day.dateText(false))", p = points
        Task {
            let u = await Task.detached { () -> URL? in
                let u = URL.temporaryDirectory.appending(path: title.replacingOccurrences(of: "/", with: "-") + ".gpx")
                return (try? Data(Importer.exportGPX(day, p, title: title).utf8).write(to: u)).map { u }
            }.value
            if let u { shared = Shared(items: [u]) }
        }
    }
}

/// Altitude over the day in the colours of what was done, or the speed.
struct ProfileChart: View {
    let day: Day
    let points: [Point]
    @State private var speed = false

    private struct Sample: Identifiable { let id: Int; let t: Date; let v: Double; let kind: String; let part: Int }

    private var samples: [Sample] {
        guard points.count > 2 else { return [] }
        let step = max(1, points.count / 420)
        var out: [Sample] = [], part = 0, last = "", seg = 0
        let segs = day.segments.filter { $0.kind != .pause }
        for i in stride(from: 0, to: points.count, by: step) {
            let p = points[i]
            while seg < segs.count && segs[seg].end < p.t { seg += 1 }
            let kind = seg < segs.count && segs[seg].start <= p.t ? segs[seg].kind.rawValue : "pause"
            // Speed keeps the fastest moment of each step, or peaks would vanish.
            let v = speed ? Unit.speedValue(Double(points[i..<min(points.count, i + step)].map(\.speed).max() ?? 0)) : Unit.heightValue(Double(p.alt))
            let t = Date(timeIntervalSince1970: p.t)
            if kind != last { if !last.isEmpty { out.append(Sample(id: out.count, t: t, v: v, kind: last, part: part)) }; part += 1; last = kind }
            out.append(Sample(id: out.count, t: t, v: v, kind: kind, part: part))
        }
        return out
    }

    var body: some View {
        let s = samples
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Heading(speed ? L("Speed") : L("Altitude"))
                Text(speed ? Unit.speedUnit : Unit.heightUnit).foregroundStyle(Ink.quiet)
                Spacer()
                Picker(L("Chart"), selection: $speed) { Text(L("Altitude")).tag(false); Text(L("Speed")).tag(true) }.pickerStyle(.segmented).fixedSize()
            }
            Chart(s) { p in
                LineMark(x: .value(L("Time"), p.t), y: .value(speed ? L("Speed") : L("Altitude"), p.v), series: .value("part", p.part))
                    .foregroundStyle(by: .value("kind", p.kind)).lineStyle(.init(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }
            .chartForegroundStyleScale([Kind.run.rawValue: Ink.red, Kind.lift.rawValue: Ink.blue, Kind.climb.rawValue: Ink.sun, Kind.pause.rawValue: Color(light: 0xA9B5CA, dark: 0x5A6C91)])
            .chartLegend(.hidden)
            .chartYScale(domain: .automatic(includesZero: speed))
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { v in
                AxisGridLine().foregroundStyle(Ink.line)
                AxisValueLabel { if let d = v.as(Date.self) { Text(Unit.clock(d.timeIntervalSince1970, day.timeZone)) } }
            } }
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 4)) { AxisGridLine().foregroundStyle(Ink.line); AxisValueLabel() } }
            .frame(height: 190)
            .accessibilityLabel(L("Profile of the day"))
            HStack(spacing: 16) {
                key(Ink.red, L("Run")); key(Ink.blue, L("Lift"))
                if day.totals.climbs > 0 { key(Ink.sun, L("Climb")) }
            }
        }
        .panel()
    }

    private func key(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 6) { Capsule().fill(c).frame(width: 16, height: 4); Text(t).font(.archivo(14, 500, relativeTo: .footnote)).foregroundStyle(Ink.quiet) }
    }
}

struct SegmentView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let day: Day
    let segment: Segment
    let points: [Point]

    var body: some View {
        let s = segment, p = points.filter { $0.t >= s.start && $0.t <= s.end }
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.title).font(.poster(38)).lineLimit(3).minimumScaleFactor(0.6)
                        Text("\(s.kind.label), \(Unit.clock(s.start, day.timeZone)) – \(Unit.clock(s.end, day.timeZone))").foregroundStyle(Ink.quiet)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    PisteMapView(tracks: [Track(day: day, points: p, speedTop: s.kind == .run ? s.maxSpeed : 0)]).frame(height: 320).clipShape(RoundedRectangle(cornerRadius: 18))
                    if s.kind == .run && p.count > 5 {
                        if s.maxSpeed > 0 { SpeedLegend(top: s.maxSpeed) }
                        RunChart(points: p)
                    }
                    StatBlock(title: s.kind.label, stats: stats(s))
                    if s.kind == .run && !s.pieces.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Heading(L("Pistes"))
                            ForEach(s.pieces, id: \.self) { q in
                                HStack(spacing: 10) {
                                    Circle().fill(Grade.color(q.grade)).frame(width: 13, height: 13).accessibilityLabel(Grade.name(q.grade))
                                    Text(q.name.isEmpty ? L("%@ run", Grade.name(q.grade)) : q.name)
                                    Spacer()
                                    Text(Unit.distance(q.metres)).font(.archivo(16, 700))
                                }
                            }
                        }
                        .panel()
                    }
                }
                .padding(16)
            }
            .background(Ink.page)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu(L("Correct")) {
                        Section(L("This was")) {
                            ForEach([Kind.run, .lift, .climb], id: \.self) { k in if k != s.kind { Button(k.label) { correct(k) } } }
                            Button(L("Nothing, ignore it"), systemImage: "xmark") { correct(nil) }
                        }
                        if !day.corrections.isEmpty { Button(L("Undo all corrections"), systemImage: "arrow.uturn.backward") { store.edit(day, analyse: true) { $0.corrections = [] }; dismiss() } }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button(L("Done")) { dismiss() } }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .font(.archivo(16, 500)).foregroundStyle(Ink.text)
    }

    private func correct(_ k: Kind?) {
        store.edit(day, analyse: true) { $0.corrections.append(Correction(start: segment.start, end: segment.end, kind: k)) }
        dismiss()
    }

    private func stats(_ s: Segment) -> [Stat] {
        switch s.kind {
        case .run:
            [Stat(L("top speed"), Unit.speed(s.maxSpeed)), Stat(L("average speed"), Unit.speed(s.averageSpeed)),
             Stat(L("downhill"), Unit.height(s.down)), Stat(L("distance"), Unit.distance(s.distance)),
             Stat(L("in motion"), Unit.time(s.moving)), Stat(L("with stops"), Unit.time(s.duration)),
             Stat(L("steepest"), "\(Unit.number(s.maxSlope))°"), Stat(L("average slope"), "\(Unit.number(s.slope))°"),
             Stat(L("top"), Unit.height(s.top)), Stat(L("bottom"), Unit.height(s.bottom))]
        default:
            [Stat(s.down > s.up ? L("downhill") : L("uphill"), Unit.height(max(s.up, s.down))), Stat(L("distance"), Unit.distance(s.distance)),
             Stat(L("time"), Unit.time(s.duration)), Stat(L("average speed"), Unit.speed(s.duration > 0 ? s.distance / s.duration : 0)),
             Stat(L("top"), Unit.height(s.top)), Stat(L("bottom"), Unit.height(s.bottom))]
        }
    }
}

struct RunChart: View {
    let points: [Point]
    private struct Sample: Identifiable { let id: Int; let d: Double; let v: Double }

    private var samples: [Sample] {
        var d = 0.0, out: [Sample] = []
        let step = max(1, points.count / 220)
        for i in points.indices {
            if i > 0 { d += points[i].distance(to: points[i - 1]) }
            if i % step == 0 { out.append(Sample(id: i, d: Unit.distanceValue(d), v: Unit.speedValue(Double(points[i].speed)))) }
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) { Heading(L("Speed along the run")); Text(Unit.speedUnit).foregroundStyle(Ink.quiet) }
            Chart(samples) {
                AreaMark(x: .value(L("Distance"), $0.d), y: .value(L("Speed"), $0.v)).foregroundStyle(Ink.red.opacity(0.16))
                LineMark(x: .value(L("Distance"), $0.d), y: .value(L("Speed"), $0.v)).foregroundStyle(Ink.red).lineStyle(.init(lineWidth: 2.2))
            }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { v in AxisGridLine().foregroundStyle(Ink.line); AxisValueLabel { if let x = v.as(Double.self) { Text("\(Unit.number(x, 1)) \(Unit.distanceUnit)") } } } }
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 4)) { AxisGridLine().foregroundStyle(Ink.line); AxisValueLabel() } }
            .frame(height: 170)
        }
        .panel()
    }
}

struct EditView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let day: Day
    @State private var title = ""
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField(day.area ?? L("Ski day"), text: $title)
                TextField(L("Note"), text: $note, axis: .vertical).lineLimit(4...10)
            }
            .navigationTitle(L("Name and note")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("Save")) {
                    let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    store.edit(day) { $0.title = t.isEmpty ? nil : t; $0.note = note.trimmingCharacters(in: .whitespacesAndNewlines) }; dismiss()
                } }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { title = day.title ?? ""; note = day.note }
    }
}

struct TrimView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let day: Day
    @State private var points: [Point] = []
    @State private var from = 0.0
    @State private var to = 1.0

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                if let a = points.first?.t, let b = points.last?.t, b > a {
                    let x = a + (b - a) * from, y = a + (b - a) * to
                    PisteMapView(tracks: [Track(day: day, points: points.filter { $0.t >= x && $0.t <= y })]).clipShape(RoundedRectangle(cornerRadius: 18))
                    Text(L("Start %@", Unit.clock(x, day.timeZone))).font(.archivo(16, 700))
                    Slider(value: $from, in: 0...1) { _ in from = min(from, to - 0.01) }.accessibilityLabel(L("Start"))
                    Text(L("End %@", Unit.clock(y, day.timeZone))).font(.archivo(16, 700))
                    Slider(value: $to, in: 0...1) { _ in to = max(to, from + 0.01) }.accessibilityLabel(L("End"))
                    Text(L("Nothing is lost: the full recording is kept and can be brought back here.")).font(.archivo(14, 500)).foregroundStyle(Ink.quiet)
                } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .padding(20)
            .background(Ink.page)
            .navigationTitle(L("Trim start and end")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("Save")) {
                    guard let a = points.first?.t, let b = points.last?.t else { return }
                    store.edit(day, analyse: true) { $0.trimStart = from > 0.002 ? a + (b - a) * from : nil; $0.trimEnd = to < 0.998 ? a + (b - a) * to : nil }
                    dismiss()
                } }
            }
        }
        .task {
            points = await store.points(day)
            if let a = points.first?.t, let b = points.last?.t, b > a { from = ((day.trimStart ?? a) - a) / (b - a); to = ((day.trimEnd ?? b) - a) / (b - a) }
        }
    }
}
