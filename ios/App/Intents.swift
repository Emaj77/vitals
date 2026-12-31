import AppIntents

struct QuotaIntent: AppIntent {
    static let title: LocalizedStringResource = "AI 额度"

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let snapshot = try await API.fetch()
        let text = snapshot.quotaGroups(at: .now).map { "\($0.name) 剩 \(percent($0.total.tightest(at: .now).left(at: .now)))" }.joined(separator: "，")
        return .result(dialog: "\(text.isEmpty ? "还没有额度数据" : text)")
    }
}

struct HealthIntent: AppIntent {
    static let title: LocalizedStringResource = "服务器状态"

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let issues = try await API.fetch().issues(at: .now)
        return .result(dialog: "\(issues.isEmpty ? "一切正常" : issues.map { [$0.title, $0.detail].filter { !$0.isEmpty }.joined(separator: "，") }.joined(separator: "；"))")
    }
}

struct VitalsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: QuotaIntent(), phrases: ["\(.applicationName) 额度", "用 \(.applicationName) 查额度"], shortTitle: "AI 额度", systemImageName: "gauge.with.dots.needle.50percent")
        AppShortcut(intent: HealthIntent(), phrases: ["\(.applicationName) 状态", "用 \(.applicationName) 查状态"], shortTitle: "服务器状态", systemImageName: "waveform.path.ecg")
    }
}
