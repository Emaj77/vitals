import ActivityKit
import SwiftUI
import WidgetKit

struct UsageWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "usage", provider: Provider()) { entry in
            UsageEntryView(entry: entry)
        }
        .configurationDisplayName("AI 用量")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct UsageEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StatusEntry

    var body: some View {
        UsageWidgetView(usage: entry.snapshot?.usage, family: family)
            .opacity(entry.stale ? 0.5 : 1)
            .containerBackground(for: .widget) { WidgetBackdrop() }
            .widgetURL(URL(string: "vitals://usage"))
    }
}

struct ResetLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ResetAttributes.self) { context in
            HStack(spacing: 14) {
                Logo(name: context.attributes.service, size: 44)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(context.attributes.service).font(.system(size: 16, weight: .semibold))
                        Text(context.attributes.window).font(.system(size: 13)).foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        countdown(context).font(.system(size: 20, weight: .bold, design: .rounded))
                    }
                    bar(context)
                }
            }
            .padding(16)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Logo(name: context.attributes.service, size: 40).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.center) {
                    Text("\(context.attributes.service) \(context.attributes.window)").font(.system(size: 15, weight: .semibold)).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) { countdown(context).font(.system(size: 18, weight: .bold, design: .rounded)).padding(.trailing, 4) }
                DynamicIslandExpandedRegion(.bottom) { bar(context).padding(.horizontal, 4) }
            } compactLeading: {
                Logo(name: context.attributes.service, size: 22)
            } compactTrailing: {
                countdown(context).font(.system(size: 13, weight: .semibold)).frame(width: 52)
            } minimal: {
                Logo(name: context.attributes.service, size: 22)
            }
            .keylineTint(.cyan)
        }
    }

    @ViewBuilder private func countdown(_ context: ActivityViewContext<ResetAttributes>) -> some View {
        if context.isStale || context.attributes.reset <= .now {
            Text("已恢复").foregroundStyle(.green)
        } else {
            Text(timerInterval: Date.now...context.attributes.reset, countsDown: true).monospacedDigit().multilineTextAlignment(.trailing).foregroundStyle(.cyan)
        }
    }

    private func bar(_ context: ActivityViewContext<ResetAttributes>) -> some View {
        ProgressView(timerInterval: context.attributes.start...context.attributes.reset, countsDown: false) {} currentValueLabel: {}.tint(.cyan)
    }
}
