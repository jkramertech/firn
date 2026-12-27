import FirnCore
import SwiftUI

/// The first screen: a poster with one button, and while recording the numbers of the day.
struct SkiView: View {
    @Environment(Store.self) private var store
    @Environment(Recorder.self) private var recorder
    let open: () -> Void
    @State private var page = 0
    @State private var stopping = false
    @State private var empty: (Day, [Point])?
    @State private var problem: String?
    @State private var tracks: [Track] = []

    var body: some View {
        Group { if recorder.isRecording { live } else { idle } }
            .alert(L("No runs were recorded"), isPresented: Binding(get: { empty != nil }, set: { if !$0 { empty = nil } })) {
                Button(L("Save anyway")) { if let e = empty { keep(e) } }
                Button(L("Delete recording"), role: .destructive) { recorder.clear() }
            }
            .alert(L("Could not save the day"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") {}
            } message: { Text(L("The recording is kept and goes on at the next start.") + "\n" + (problem ?? "")) }
    }

    // MARK: Before the day

    private var idle: some View {
        let p = Palette.now(), season = store.days.first?.season, days = store.days.filter { $0.season == season }
        return ZStack {
            Mountains(palette: p, ridge: store.days.first?.ridge ?? [], horizon: 0.36, foot: 0.56).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.archivo(17, 700))
                Text(L("Ready to ski")).font(.poster(62)).tracking(-1.5).lineSpacing(-8).minimumScaleFactor(0.6).padding(.top, 6)
                Spacer()
                VStack(alignment: .leading, spacing: 18) {
                    if let season, !days.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L("Season %@", seasonName(season))).font(.archivo(16, 700))
                            HStack(alignment: .top) {
                                big("\(days.count)", days.count == 1 ? L("day") : L("days"))
                                big(Unit.number(Unit.heightValue(days.reduce(0) { $0 + $1.totals.descent })), Unit.imperial ? L("feet down") : L("metres down"))
                                big("\(days.reduce(0) { $0 + $1.totals.runs })", L("runs"))
                            }
                        }
                    }
                    Button { recorder.start(); page = 0 } label: {
                        Text(L("Start")).font(.archivo(24, 850, width: 90)).frame(maxWidth: .infinity).frame(height: 68)
                            .background(Ink.red).foregroundStyle(.white)
                    }
                    .accessibilityIdentifier("start")
                }
                .foregroundStyle(p.onNear)
            }
            .foregroundStyle(p.onSky)
            .padding(24)
        }
    }

    private func big(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v).font(.archivo(30, 850, width: 80, scales: false)).lineLimit(1).minimumScaleFactor(0.6)
            Text(l).font(.archivo(13, 600, scales: false)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    // MARK: On the slopes

    @ViewBuilder private var live: some View {
        if let day = recorder.day {
            TabView(selection: $page) {
                speedPage(day).tag(0)
                statsPage(day).tag(1)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(L("Today")).font(.poster(46))
                        if day.segments.isEmpty { Text(L("Runs and lifts appear here as you ski them.")).foregroundStyle(Ink.quiet) }
                        else { SegmentList(day: day, newestFirst: true).panel() }
                    }
                    .padding(20).padding(.bottom, 70)
                }
                .background(Ink.page).tag(2)
                PisteMapView(tracks: tracks, follow: true, bottomInset: 70, showPistes: true).ignoresSafeArea(edges: .top).tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background { if page == 0 { VStack(spacing: 0) { Palette.now().sky; Palette.now().near }.ignoresSafeArea() } else { Ink.page.ignoresSafeArea() } }
            .overlay(alignment: .bottom) { pages }
            .overlay(alignment: .top) { warning }
            // The line on the map follows every few seconds, and only while someone looks at it.
            .task(id: page == 3 ? recorder.revision : -1) {
                guard page == 3 else { return }
                let p = recorder.points
                tracks = [await Task.detached { Track(day: day, points: p) }.value]
            }
        }
    }

    private func speedPage(_ day: Day) -> some View {
        let p = Palette.now(), t = day.totals
        return ZStack {
            Mountains(palette: p, ridge: day.ridge, horizon: 0.40, foot: 0.56).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Label { Text(headline) } icon: { StateIcon(state: recorder.state.rawValue, lift: recorder.liftType) }.font(.archivo(20, 800, width: 90, scales: false)).lineLimit(1)
                    Spacer()
                    Text(day.date, style: .timer).font(.archivo(17, 700, scales: false)).monospacedDigit().multilineTextAlignment(.trailing).frame(maxWidth: 90, alignment: .trailing)
                }
                Text(recorder.place.isEmpty ? " " : recorder.place).font(.archivo(16, 600, scales: false)).lineLimit(1).padding(.top, 2)
                Text(Unit.number(Unit.speedValue(recorder.speed)))
                    .font(.poster(168)).tracking(-6).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).padding(.vertical, -22).padding(.top, 8)
                    .contentTransition(.numericText()).accessibilityIdentifier("speed")
                HStack { Text(Unit.speedUnit); Spacer(); Text(L("Top %@", Unit.speed(t.maxSpeed))) }.font(.archivo(18, 750, scales: false))
                Spacer()
                VStack(spacing: 18) {
                    HStack(alignment: .top) {
                        big(Unit.number(Unit.heightValue(t.descent)), Unit.imperial ? L("feet down") : L("metres down"))
                        big("\(t.runs)", L("runs"))
                        big(Unit.number(Unit.heightValue(recorder.altitude)), L("%@ altitude", Unit.heightUnit))
                    }
                    HoldButton(text: stopping ? L("Saving") : L("Hold to stop"), action: stop)
                }
                .foregroundStyle(p.onNear).padding(.bottom, 54)
            }
            .foregroundStyle(p.onSky)
            .padding(24)
        }
    }

    /// Swiping works too, but not out of the map, which moves itself. Large enough for gloves.
    private var pages: some View {
        HStack(spacing: 4) {
            ForEach(Array([("speedometer", L("Speed")), ("number", L("Stats")), ("list.bullet", L("Runs and lifts")), ("map.fill", L("Map"))].enumerated()), id: \.offset) { i, x in
                Button { withAnimation { page = i } } label: {
                    Image(systemName: x.0).font(.system(size: 18, weight: .bold)).frame(width: 62, height: 44)
                        .background(page == i ? Ink.red : .clear, in: Capsule()).foregroundStyle(page == i ? .white : Ink.text).contentShape(Rectangle())
                }
                .accessibilityLabel(x.1).accessibilityIdentifier("page.\(i)").accessibilityAddTraits(page == i ? .isSelected : [])
            }
        }
        .padding(4).background(Ink.card, in: Capsule()).padding(.bottom, 8)
    }

    private var headline: String {
        if recorder.state == .pause && recorder.runNumber == 0 { return L("Recording") }
        return recorder.state == .run ? L("Run %d", max(1, recorder.runNumber)) : stateName(recorder.state.rawValue)
    }

    private func statsPage(_ day: Day) -> some View {
        let t = day.totals
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(L("So far")).font(.poster(46))
                StatBlock(title: L("Speed"), stats: [Stat(L("top speed"), Unit.speed(t.maxSpeed)), Stat(L("average on runs"), Unit.speed(t.averageSpeed))])
                StatBlock(title: L("Runs and lifts"), stats: [
                    Stat(L("runs"), "\(t.runs)"), Stat(L("lifts"), "\(t.lifts)"),
                    Stat(L("downhill"), Unit.height(t.descent)), Stat(L("uphill by lift"), Unit.height(t.liftAscent)),
                    Stat(L("on skis"), Unit.distance(t.skiDistance)), Stat(L("on lifts"), Unit.distance(t.liftDistance)),
                ] + (t.climbs > 0 ? [Stat(L("climbed"), Unit.height(t.climbAscent)), Stat(L("climbing"), Unit.time(t.climbTime))] : []))
                StatBlock(title: L("Altitude"), stats: [
                    Stat(L("now"), Unit.height(recorder.altitude)), Stat(L("highest point"), Unit.height(t.top)),
                    Stat(L("lowest point"), Unit.height(t.bottom)), Stat(L("steepest"), "\(Unit.number(t.maxSlope))°"),
                ])
                TimeSplit(totals: t)
            }
            .padding(20).padding(.bottom, 70)
        }
        .background(Ink.page)
    }

    @ViewBuilder private var warning: some View {
        let text: String? = recorder.denied ? L("Firn may not use your location. Allow it in Settings.")
            : recorder.imprecise ? L("Precise Location is off. Turn it on in Settings.")
            : recorder.last == nil ? L("Searching for GPS") : nil
        if let text {
            Button { if recorder.denied || recorder.imprecise, let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } } label: {
                Text(text).font(.archivo(15, 700)).padding(.horizontal, 16).padding(.vertical, 10).background(Ink.navy, in: Capsule()).foregroundStyle(.white)
            }
            .padding(.top, 58)
        }
    }

    private func stop() {
        guard !stopping else { return }
        stopping = true
        Task {
            if let done = await recorder.stop() { if done.0.totals.runs + done.0.totals.climbs == 0 { empty = done } else { keep(done) } }
            stopping = false
        }
    }

    private func keep(_ d: (Day, [Point])) {
        do { try store.add(d.0, d.1); recorder.clear(); open() } catch { problem = error.localizedDescription }
    }
}

/// Stops only after a full second, so a glove or a pocket cannot end the day.
struct HoldButton: View {
    let text: String
    let action: () -> Void
    @State private var held = false

    var body: some View {
        Text(text).font(.archivo(22, 850, width: 90, scales: false)).foregroundStyle(Ink.navy)
            .frame(maxWidth: .infinity).frame(height: 66)
            .background(alignment: .leading) {
                GeometryReader { g in Rectangle().fill(Ink.sun).frame(width: held ? g.size.width : 0) }
            }
            .background(.white)
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 1.1, maximumDistance: 60) {
                UINotificationFeedbackGenerator().notificationOccurred(.success); held = false; action()
            } onPressingChanged: { p in withAnimation(p ? .linear(duration: 1.1) : .easeOut(duration: 0.2)) { held = p } }
            .accessibilityAddTraits(.isButton).accessibilityAction { action() }.accessibilityIdentifier("stop")
    }
}
