import SwiftUI
import WidgetKit
import ActivityKit

@main
struct LycroWidgetBundle: WidgetBundle {
    var body: some Widget {
        ProgressLiveActivity()
    }
}

private let ink = Color(red: 0.13, green: 0.11, blue: 0.08)
private let gold = Color(red: 0.99, green: 0.80, blue: 0.35)

struct ProgressLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ProgressAttributes.self) { ctx in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "music.note.list").foregroundStyle(gold)
                    Text(ctx.state.title).font(.headline)
                    Spacer()
                    if ctx.state.total > 0 { Text("\(ctx.state.done)/\(ctx.state.total)").font(.subheadline.monospacedDigit()) }
                }
                if ctx.state.total > 0 { ProgressView(value: ctx.state.fraction).tint(gold) } else { ProgressView().tint(gold) }
            }
            .padding(16)
            .activityBackgroundTint(Color.black.opacity(0.85))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "music.note.list").foregroundStyle(gold) }
                DynamicIslandExpandedRegion(.trailing) {
                    if ctx.state.total > 0 { Text("\(ctx.state.done)/\(ctx.state.total)").font(.subheadline.monospacedDigit()) }
                }
                DynamicIslandExpandedRegion(.center) { Text(ctx.state.title).font(.headline) }
                DynamicIslandExpandedRegion(.bottom) {
                    if ctx.state.total > 0 { ProgressView(value: ctx.state.fraction).tint(gold) } else { ProgressView().tint(gold) }
                }
            } compactLeading: {
                Image(systemName: "music.note.list").foregroundStyle(gold)
            } compactTrailing: {
                if ctx.state.total > 0 {
                    Text("\(Int(ctx.state.fraction * 100))%").font(.caption2.monospacedDigit())
                } else { ProgressView() }
            } minimal: {
                if ctx.state.total > 0 {
                    ProgressView(value: ctx.state.fraction).progressViewStyle(.circular).tint(gold)
                } else { Image(systemName: "music.note.list").foregroundStyle(gold) }
            }
        }
    }
}
