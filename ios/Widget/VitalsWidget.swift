import AppIntents
import SwiftUI
import WidgetKit

struct RefreshIntent: AppIntent {
    static let title: LocalizedStringResource = "刷新"
    static let isDiscoverable = false

    // 执行完系统会自动重新加载时间线
    func perform() async throws -> some IntentResult { .result() }
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> StatusEntry { StatusEntry(date: .now, snapshot: .sample()) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (StatusEntry) -> Void) {
        completion(StatusEntry(date: .now, snapshot: API.cached ?? .sample()))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<StatusEntry>) -> Void) {
        Task {
            let snapshot = (try? await API.fetch()) ?? API.cached
            let now = Date.now
            // 额度重置、数据变旧这两类变化不用联网，提前排进时间线
            var dates = [now, now.addingTimeInterval(3600)]
            for window in snapshot?.quotas.flatMap(\.windows) ?? [] {
                if let reset = window.resetsAt, reset > now, reset < now.addingTimeInterval(86400) { dates.append(reset) }
            }
            completion(Timeline(
                entries: dates.sorted().map { StatusEntry(date: $0, snapshot: snapshot) },
                policy: .after(now.addingTimeInterval(15 * 60))
            ))
        }
    }
}

struct EntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StatusEntry

    var body: some View {
        StatusWidgetView(entry: entry, family: family) {
            Button(intent: RefreshIntent()) { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.plain).accessibilityLabel("刷新")
        }
        .containerBackground(for: .widget) { WidgetBackdrop() }
    }
}

struct PushHandler: WidgetPushHandler {
    func pushTokenDidChange(_ pushInfo: WidgetPushInfo, widgets: [WidgetInfo]) {
        let token = pushInfo.token
        Task { _ = try? await API.register(token: token, kind: "widget") }
    }
}

@main
struct VitalsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "status", provider: Provider()) { EntryView(entry: $0) }
            .configurationDisplayName("Vitals")
            .description("订阅额度、VPS 和 Mac mini")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular])
            .pushHandler(PushHandler.self)
    }
}
