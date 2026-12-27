import ActivityKit
import SwiftUI
import WidgetKit

@main
struct FirnWidgets: WidgetBundle { var body: some Widget { SkiLiveActivity() } }

struct SkiLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SkiActivity.self) { c in
            LockScreen(state: c.state, started: c.attributes.started).activityBackgroundTint(Ink.navy).activitySystemActionForegroundColor(.white)
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Label(stateName(c.state.state), systemImage: stateIcon(c.state.state)).font(.archivo(16, 750, scales: false)) }
                DynamicIslandExpandedRegion(.trailing) { Text(c.attributes.started, style: .timer).font(.archivo(16, 700, scales: false)).monospacedDigit().multilineTextAlignment(.trailing).frame(maxWidth: 80, alignment: .trailing) }
                DynamicIslandExpandedRegion(.bottom) { Numbers(state: c.state) }
            } compactLeading: {
                Image(systemName: stateIcon(c.state.state)).foregroundStyle(Ink.sun)
            } compactTrailing: {
                Text(c.state.descent).font(.archivo(14, 800, width: 84, scales: false)).monospacedDigit()
            } minimal: { Image(systemName: stateIcon(c.state.state)).foregroundStyle(Ink.sun) }
            .keylineTint(Ink.sun)
        }
    }
}

struct LockScreen: View {
    let state: SkiActivity.ContentState
    let started: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: stateIcon(state.state)).foregroundStyle(Ink.sun)
                Text(state.place.isEmpty ? stateName(state.state) : state.place).lineLimit(1)
                Spacer()
                Text(started, style: .timer).monospacedDigit().multilineTextAlignment(.trailing).frame(maxWidth: 80, alignment: .trailing)
            }
            .font(.archivo(16, 700, scales: false))
            Numbers(state: state)
        }
        .foregroundStyle(.white).padding(16)
    }
}

struct Numbers: View {
    let state: SkiActivity.ContentState

    var body: some View {
        HStack(alignment: .top) {
            cell(state.descent, L("downhill")); cell("\(state.runs)", L("runs")); cell(state.top, L("top speed"))
        }
    }

    private func cell(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v).font(.archivo(25, 850, width: 80, scales: false)).lineLimit(1).minimumScaleFactor(0.6).monospacedDigit()
            Text(l).font(.archivo(13, 550, scales: false)).opacity(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
