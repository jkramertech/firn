import FirnCore
import SwiftUI

struct Stat: Identifiable {
    let label: String
    let value: String
    var id: String { label }
    init(_ label: String, _ value: String) { self.label = label; self.value = value }
}

/// Numbers in two columns under a heading.
struct StatBlock: View {
    let title: String
    let stats: [Stat]
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(title)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: type.isAccessibilitySize ? 1 : 2), alignment: .leading, spacing: 16) {
                ForEach(stats) { s in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(s.value).font(.archivo(25, 800, width: 84, relativeTo: .title2)).lineLimit(1).minimumScaleFactor(0.6)
                        Text(s.label).font(.archivo(14, 500, relativeTo: .footnote)).foregroundStyle(Ink.quiet)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .panel()
    }
}

struct Heading: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.archivo(19, 800, width: 92, relativeTo: .headline)).accessibilityAddTraits(.isHeader) }
}

extension View {
    /// Keeps scrolled text from running into the clock where there is no navigation bar.
    func calmTop() -> some View {
        safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 1).background(Ink.page.opacity(0.95).ignoresSafeArea(edges: .top)) }
    }

    func panel() -> some View {
        frame(maxWidth: .infinity, alignment: .leading).padding(18).background(Ink.card, in: RoundedRectangle(cornerRadius: 18))
    }
}

/// How a day was spent, as one bar with its legend.
struct TimeSplit: View {
    let totals: Totals

    private var parts: [(String, Double, Color)] {
        [(L("Skiing"), totals.skiTime, Ink.red), (L("Lift"), totals.liftTime, Ink.blue), (L("Climbing"), totals.climbTime, Ink.sun),
         (L("Break"), totals.pauseTime, Color(light: 0x8A98B3, dark: 0x7485A6)), (L("Waiting and standing"), totals.waitTime, Color(light: 0xC8D2E1, dark: 0x3C4F75))].filter { $0.1 >= 30 }
    }

    var body: some View {
        let sum = max(1, parts.reduce(0) { $0 + $1.1 })
        VStack(alignment: .leading, spacing: 12) {
            Heading(L("Time"))
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(parts, id: \.0) { p in Rectangle().fill(p.2).frame(width: max(3, (g.size.width - 2 * Double(parts.count - 1)) * p.1 / sum)) }
                }
            }
            .frame(height: 22).clipShape(RoundedRectangle(cornerRadius: 5)).accessibilityHidden(true)
            ForEach(parts, id: \.0) { p in
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 3).fill(p.2).frame(width: 12, height: 12)
                    Text(p.0)
                    Spacer()
                    Text(Unit.time(p.1)).font(.archivo(16, 700)).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
        .panel()
    }
}

struct SegmentRow: View {
    let segment: Segment
    var number: Int?
    let zone: TimeZone

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if let number {
                    RoundedRectangle(cornerRadius: 9).fill(segment.grade > 0 ? Grade.color(segment.grade) : Ink.red)
                    Text("\(number)").font(.archivo(16, 800, width: 88, scales: false)).foregroundStyle(.white)
                } else {
                    StateIcon(state: segment.kind.rawValue, lift: segment.liftType).foregroundStyle(Ink.quiet)
                }
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(segment.title).font(.archivo(16, segment.kind == .run ? 700 : 500)).lineLimit(2)
                Text(detail).font(.archivo(14, 500, relativeTo: .footnote)).foregroundStyle(Ink.quiet)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if segment.kind == .run { Text(Unit.speed(segment.maxSpeed, 0)).font(.archivo(16, 750, width: 90)) }
                Text(Unit.clock(segment.start, zone)).font(.archivo(14, 500, relativeTo: .footnote)).foregroundStyle(Ink.quiet)
            }
            .monospacedDigit()
        }
        .foregroundStyle(segment.kind == .run ? Ink.text : Ink.quiet)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        switch segment.kind {
        case .run: "\(Unit.height(segment.down)) ↓  \(Unit.distance(segment.distance))"
        case .lift: "\(Unit.height(max(segment.up, segment.down))) \(segment.down > segment.up ? "↓" : "↑")  \(Unit.time(segment.duration))"
        case .climb: "\(Unit.height(segment.up)) ↑  \(Unit.time(segment.duration))"
        case .pause: Unit.time(segment.duration)
        }
    }
}

struct SegmentList: View {
    let day: Day
    var newestFirst = false
    var select: ((Segment) -> Void)?

    var body: some View {
        var n = 0
        let rows = day.segments.map { s -> (Segment, Int?) in if s.kind == .run { n += 1; return (s, n) }; return (s, nil) }
        VStack(spacing: 0) {
            ForEach(newestFirst ? rows.reversed() : rows, id: \.0.id) { s, i in
                // No disabled buttons: iOS greys them out, and these are for reading.
                if let select, s.kind != .pause {
                    Button { select(s) } label: { SegmentRow(segment: s, number: i, zone: day.timeZone) }
                        .buttonStyle(.plain).accessibilityIdentifier("segment.\(s.kind.rawValue)")
                } else { SegmentRow(segment: s, number: i, zone: day.timeZone) }
                if s.id != (newestFirst ? rows.first : rows.last)?.0.id { Divider().overlay(Ink.line) }
            }
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

struct Shared: Identifiable { let id = UUID(); let items: [Any] }
