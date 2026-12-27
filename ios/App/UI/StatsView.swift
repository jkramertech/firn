import Charts
import FirnCore
import SwiftUI

struct StatsView: View {
    @Environment(Store.self) private var store
    /// Nil shows all seasons together.
    @State private var season: Int?
    @State private var chosen = false

    private var seasons: [Int] { Array(Set(store.days.map(\.season))).sorted(by: >) }
    private var days: [Day] { store.days.filter { season == nil || $0.season == season } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    if days.isEmpty { Text(L("Your numbers appear after the first ski day.")).panel() } else { content }
                }
                .padding(.horizontal, 16).padding(.bottom, 30)
            }
            .background(Ink.page).calmTop()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { DayView(id: $0) }
        }
        .onChange(of: seasons, initial: true) { if !chosen { season = seasons.first } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(season.map { L("Season %@", seasonName($0)) } ?? L("All seasons")).font(.poster(46)).tracking(-1).lineLimit(1).minimumScaleFactor(0.6)
            if seasons.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { chip(nil, L("All")); ForEach(seasons, id: \.self) { chip($0, seasonName($0)) } }
                }
            }
        }
        .padding(.top, 20)
    }

    private func chip(_ s: Int?, _ t: String) -> some View {
        Button { season = s; chosen = true } label: {
            Text(t).font(.archivo(15, 700)).padding(.horizontal, 16).padding(.vertical, 10)
                .background(season == s ? Ink.red : Ink.card, in: Capsule()).foregroundStyle(season == s ? .white : Ink.text)
        }
        .accessibilityAddTraits(season == s ? .isSelected : [])
    }

    @ViewBuilder private var content: some View {
        let d = days, t = sum(d)
        hero(d, t)
        chart(d)
        records(d)
        StatBlock(title: L("Altogether"), stats: [
            Stat(L("on skis"), Unit.distance(t.skiDistance)), Stat(L("average on runs"), Unit.speed(t.averageSpeed)),
            Stat(L("lifts"), "\(t.lifts)"), Stat(L("uphill by lift"), Unit.height(t.liftAscent)),
            Stat(L("downhill per day"), Unit.height(t.descent / Double(d.count))), Stat(L("runs per day"), Unit.number(Double(t.runs) / Double(d.count), 1)),
        ] + (t.climbs > 0 ? [Stat(L("climbed"), Unit.height(t.climbAscent)), Stat(L("climbing"), Unit.time(t.climbTime))] : []))
        TimeSplit(totals: t)
        grades(d)
        ranking(L("Favourite pistes"), names(d, .run), L("%d×"))
        ranking(L("Favourite lifts"), names(d, .lift), L("%d×"))
        ranking(L("Ski areas"), Dictionary(grouping: d.compactMap(\.area)) { $0 }.map { ($0.key, $0.value.count) }, L("%d days"))
    }

    private func sum(_ d: [Day]) -> Totals {
        var t = Totals()
        for x in d.map(\.totals) {
            t.runs += x.runs; t.lifts += x.lifts; t.climbs += x.climbs; t.descent += x.descent; t.liftAscent += x.liftAscent; t.climbAscent += x.climbAscent
            t.skiDistance += x.skiDistance; t.liftDistance += x.liftDistance; t.skiTime += x.skiTime; t.liftTime += x.liftTime; t.climbTime += x.climbTime
            t.pauseTime += x.pauseTime; t.waitTime += x.waitTime
        }
        return t
    }

    private func hero(_ d: [Day], _ t: Totals) -> some View {
        let p = season.map { [Palette.morning, .evening, .noon, .glow][$0 % 4] } ?? .night
        return ZStack(alignment: .topLeading) {
            Mountains(palette: p, ridge: d.max { $0.totals.descent < $1.totals.descent }?.ridge ?? [], seed: season ?? 1, horizon: 0.47, foot: 0.69)
            VStack(alignment: .leading, spacing: 0) {
                Text(Unit.number(Unit.heightValue(t.descent))).font(.poster(72)).tracking(-2).lineLimit(1).minimumScaleFactor(0.5)
                Text(Unit.imperial ? L("feet down") : L("metres down")).font(.archivo(20, 800, width: 86, scales: false))
                Spacer()
                HStack {
                    cell("\(d.count)", d.count == 1 ? L("day") : L("days")); cell("\(t.runs)", L("runs")); cell(Unit.time(t.skiTime), L("skiing"))
                }
                .foregroundStyle(p.onNear)
            }
            .foregroundStyle(p.onSky).padding(20)
        }
        .frame(height: 340).clipShape(RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }

    private func cell(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v).font(.archivo(26, 850, width: 80, scales: false)).lineLimit(1).minimumScaleFactor(0.6); Text(l).font(.archivo(13, 600, scales: false))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func chart(_ d: [Day]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) { Heading(season == nil ? L("Downhill per season") : L("Downhill per day")); Text(Unit.heightUnit).foregroundStyle(Ink.quiet) }
            Group {
                if season == nil {
                    Chart(seasons.reversed(), id: \.self) { y in
                        BarMark(x: .value(L("Season"), seasonName(y)), y: .value(L("Downhill"), Unit.heightValue(d.filter { $0.season == y }.reduce(0) { $0 + $1.totals.descent })), width: .ratio(0.6))
                            .foregroundStyle(Ink.red).cornerRadius(4)
                    }
                } else {
                    Chart(d.reversed()) { x in
                        BarMark(x: .value(L("Day"), x.id.uuidString), y: .value(L("Downhill"), Unit.heightValue(x.totals.descent)), width: .ratio(0.7)).foregroundStyle(Ink.red).cornerRadius(4)
                    }
                    .chartXAxis { AxisMarks(values: ticks(d)) { v in
                        AxisValueLabel { if let id = v.as(String.self), let x = d.first(where: { $0.id.uuidString == id }) { Text(shortDate(x)) } }
                    } }
                }
            }
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 4)) { AxisGridLine().foregroundStyle(Ink.line); AxisValueLabel() } }
            .frame(height: 180)
        }
        .panel()
    }

    private func ticks(_ d: [Day]) -> [String] { let step = max(1, (d.count + 4) / 5); return stride(from: 0, to: d.count, by: step).map { d.reversed()[$0].id.uuidString } }

    private func shortDate(_ d: Day) -> String { var f = Date.FormatStyle().day().month(.abbreviated); f.timeZone = d.timeZone; return d.date.formatted(f) }

    private func records(_ d: [Day]) -> some View {
        func best(_ label: String, _ v: (Totals) -> Double, _ text: (Double) -> String) -> (String, String, Day)? {
            d.max { v($0.totals) < v($1.totals) }.flatMap { v($0.totals) > 0 ? (label, text(v($0.totals)), $0) : nil }
        }
        let rows = [
            best(L("Top speed"), { $0.maxSpeed }, { Unit.speed($0) }), best(L("Most downhill"), { $0.descent }, Unit.height),
            best(L("Most runs"), { Double($0.runs) }, { Unit.number($0) }), best(L("Most time skiing"), { $0.skiTime }, Unit.time),
            best(L("Longest run"), { $0.longestRun }, Unit.distance), best(L("Biggest descent"), { $0.biggestDrop }, Unit.height),
            best(L("Highest point"), { $0.top }, Unit.height), best(L("Steepest slope"), { $0.maxSlope }, { "\(Unit.number($0))°" }),
        ].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 4) {
            Heading(L("Records"))
            ForEach(rows, id: \.0) { r in
                NavigationLink(value: r.2.id) {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) { Text(r.0).font(.archivo(16, 650)); Text("\(r.2.name), \(shortDate(r.2))").font(.archivo(14, 500, relativeTo: .footnote)).foregroundStyle(Ink.quiet).lineLimit(1) }
                        Spacer(minLength: 10)
                        Text(r.1).font(.archivo(20, 800, width: 86, relativeTo: .title3))
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.quiet)
                    }
                    .padding(.vertical, 9).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if r.0 != rows.last?.0 { Divider().overlay(Ink.line) }
            }
        }
        .panel()
    }

    @ViewBuilder private func grades(_ d: [Day]) -> some View {
        let pieces = d.flatMap(\.segments).filter { $0.kind == .run }.flatMap(\.pieces)
        let m = Dictionary(grouping: pieces) { $0.grade >= 5 ? 5 : $0.grade }.mapValues { $0.reduce(0) { $0 + $1.metres } }.filter { $0.key > 0 && $0.value > 100 }.sorted { $0.key < $1.key }
        if !m.isEmpty {
            let top = m.map(\.value).max()!
            VStack(alignment: .leading, spacing: 12) {
                Heading(L("By difficulty"))
                ForEach(m, id: \.key) { g, metres in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack { Text(Grade.name(g)); Spacer(); Text(Unit.distance(metres)).font(.archivo(16, 700)) }
                        GeometryReader { r in RoundedRectangle(cornerRadius: 4).fill(Grade.color(g)).frame(width: max(4, r.size.width * metres / top)) }.frame(height: 10).accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .panel()
        }
    }

    private func names(_ d: [Day], _ k: Kind) -> [(String, Int)] {
        var n: [String: Int] = [:]
        for s in d.flatMap(\.segments) where s.kind == k { for x in Set(s.pieces.map(\.name)) where !x.isEmpty { n[x, default: 0] += 1 } }
        return n.map { ($0.key, $0.value) }
    }

    @ViewBuilder private func ranking(_ title: String, _ list: [(String, Int)], _ format: String) -> some View {
        let top = list.sorted { ($1.1, $0.0) < ($0.1, $1.0) }.prefix(8)
        if !top.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Heading(title)
                ForEach(top, id: \.0) { r in HStack(alignment: .firstTextBaseline) { Text(r.0); Spacer(minLength: 12); Text(String(format: format, r.1)).font(.archivo(16, 700)).monospacedDigit() }.accessibilityElement(children: .combine) }
            }
            .panel()
        }
    }
}
