import ActivityKit
import SwiftUI

/// 系统最多让实时活动运行 8 小时，更久才恢复的不提供。
struct ResetTimer: View {
    let service: String
    let window: Quota.Window
    @State private var running = false

    var body: some View {
        if let reset = window.resetsAt, reset > .now, reset.timeIntervalSinceNow <= 8 * 3600 {
            Button(running ? "停止倒计时" : "倒计时到 \(clock(reset))", systemImage: running ? "stop.fill" : "timer") {
                Task { await toggle(reset) }
            }
            .sensoryFeedback(.success, trigger: running)
            .onAppear { running = current != nil }
        }
    }

    private var current: Activity<ResetAttributes>? {
        Activity<ResetAttributes>.activities.first { $0.attributes.service == service && $0.attributes.window == window.label && $0.attributes.reset > .now }
    }

    private func toggle(_ reset: Date) async {
        if let id = current?.id {
            await Self.end { $0.id == id }
            running = false
            return
        }
        await Self.end { $0.attributes.reset <= .now } // 过期的一并收掉
        let attributes = ResetAttributes(service: service, window: window.label, start: .now, reset: reset)
        running = (try? Activity.request(attributes: attributes, content: .init(state: .init(), staleDate: reset))) != nil
    }

    private nonisolated static func end(where match: @Sendable (Activity<ResetAttributes>) -> Bool) async {
        for activity in Activity<ResetAttributes>.activities where match(activity) { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}
