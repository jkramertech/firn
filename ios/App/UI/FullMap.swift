import FirnCore
import SwiftUI

struct FullMap: View {
    @Environment(\.dismiss) private var dismiss
    let day: Day
    let track: Track
    @AppStorage("satellite") private var satellite = false
    @State private var showPistes = false
    @State private var showLifts = true
    @State private var index = 0

    private var runs: [Segment] { day.segments.filter { $0.kind == .run } }
    private var selected: Segment? { index == 0 ? nil : runs[index - 1] }

    var body: some View {
        VStack(spacing: 0) {
            PisteMapView(tracks: [track.showing(selected, lifts: showLifts)], showPistes: showPistes)
                .ignoresSafeArea(edges: .top)
                .overlay(alignment: .top) {
                    HStack {
                        RoundButton(icon: "xmark", label: L("Close")) { dismiss() }.accessibilityIdentifier("map.close")
                        Spacer()
                        layers
                    }
                    .padding(16)
                }
            if !runs.isEmpty {
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        step(-1)
                        runPicker
                        step(1)
                    }
                    if track.speedTop > 0 { SpeedLegend(top: track.speedTop).padding(.horizontal, 6) }
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(Ink.card)
                .foregroundStyle(Ink.text)
            }
        }
        .background(Ink.card)
    }

    private var layers: some View {
        Menu {
            if day.totals.lifts > 0 && !runs.isEmpty && selected == nil {
                Toggle(L("My lifts"), isOn: $showLifts)
            }
            Toggle(L("Pistes and lifts"), isOn: $showPistes)
            Toggle(L("Satellite"), isOn: $satellite)
        } label: {
            Image(systemName: "square.3.layers.3d")
                .font(.system(size: 19, weight: .bold)).frame(width: 48, height: 48)
                .background(Ink.card, in: Circle()).foregroundStyle(Ink.text)
        }
        .accessibilityLabel(L("Layers")).accessibilityIdentifier("map.layers")
    }

    private func step(_ direction: Int) -> some View {
        Button {
            let count = runs.count + 1
            index = (index + direction + count) % count
        } label: {
            Image(systemName: direction > 0 ? "chevron.right" : "chevron.left")
                .font(.system(size: 18, weight: .bold)).frame(width: 46, height: 46)
                .background(Ink.page, in: Circle())
        }
        .accessibilityLabel(direction > 0 ? L("Next run") : L("Previous run"))
        .accessibilityIdentifier(direction > 0 ? "map.next" : "map.previous")
    }

    private var runPicker: some View {
        Menu {
            Picker(L("Run"), selection: $index) {
                Text(L("Whole day")).tag(0)
                ForEach(Array(runs.enumerated()), id: \.element.id) { i, run in
                    Text("\(L("Run %d", i + 1)) · \(run.title)").tag(i + 1)
                }
            }
        } label: {
            VStack(spacing: 3) {
                HStack(spacing: 5) {
                    Text(index == 0 ? L("Whole day") : L("Run %d", index)).font(.archivo(18, 800))
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold))
                }
                if let selected {
                    Text(selected.title).lineLimit(2).minimumScaleFactor(0.8)
                } else {
                    Text((runs.count == 1 ? L("1 run") : L("%d runs", runs.count)) + " · " + Unit.distance(day.totals.skiDistance))
                }
            }
            .font(.archivo(14, 600, relativeTo: .footnote))
            .frame(maxWidth: .infinity, minHeight: 46)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("map.runs")
    }
}
