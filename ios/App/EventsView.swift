import SwiftUI

struct EventsView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(Store.self) private var store
    @State private var settings = false

    var body: some View {
        NavigationStack {
            Group {
                if let feed = store.feed {
                    List {
                        if store.feedFailed { Label("连不上", systemImage: "wifi.slash").foregroundStyle(.orange) }
                        ForEach(days(feed.events), id: \.day) { day, events in
                            Section(title(day)) { ForEach(events) { EventRow(event: $0) } }
                        }
                    }
                    .overlay { if feed.events.isEmpty { ContentUnavailableView("还没有动态", systemImage: "checkmark.circle") } }
                    .refreshable { await store.refreshFeed() }
                } else if store.feedFailed {
                    ContentUnavailableView {
                        Label("连不上", systemImage: "wifi.slash")
                    } actions: {
                        Button("重试") { Task { await store.refreshFeed() } }
                    }
                } else {
                    ProgressView()
                }
            }
            .toolbar {
                Button("通知设置", systemImage: "slider.horizontal.3") { settings = true }.disabled(store.feed == nil)
            }
            .navigationTitle("动态").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $settings) { if let prefs = store.feed?.prefs { SettingsView(prefs: prefs) } }
        }
        .task(id: phase) { if phase == .active { await store.refreshFeed() } }
    }

    private func days(_ events: [Feed.Event]) -> [(day: Date, events: [Feed.Event])] {
        Dictionary(grouping: events) { Calendar.current.startOfDay(for: $0.at) }.sorted { $0.key > $1.key }.map { ($0.key, $0.value) }
    }

    private func title(_ day: Date) -> String {
        switch daysUntil(day, from: .now) {
        case 0: "今天"
        case -1: "昨天"
        default: monthDay(day)
        }
    }
}

private struct EventRow: View {
    let event: Feed.Event

    var body: some View {
        LabeledContent {
            Text(clock(event.at)).monospacedDigit()
        } label: {
            Label {
                Text(event.title)
                if !event.body.isEmpty { Text(event.body) }
            } icon: {
                Image(systemName: icon).foregroundStyle((event.level == 0 ? nil : Issue.Level(rawValue: event.level)).color)
            }
        }
    }

    private var icon: String {
        if event.level == 0 { return "checkmark.circle.fill" }
        return switch event.key.prefix(while: { $0 != ":" }) {
        case "offline": "wifi.slash"
        case "service": "xmark.octagon.fill"
        case "disk": "internaldrive.fill"
        case "mem": "memorychip.fill"
        case "quota": "gauge.with.dots.needle.100percent"
        case "renew": "creditcard.fill"
        default: "bell.fill"
        }
    }
}

private struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var prefs: Prefs

    private let kinds = [("offline", "主机离线"), ("service", "服务挂了"), ("disk", "磁盘"), ("mem", "内存"), ("quota", "AI 额度"), ("renew", "续费")]

    var body: some View {
        NavigationStack {
            Form {
                Section("推送") {
                    ForEach(kinds, id: \.0) { key, name in
                        Toggle(name, isOn: Binding(
                            get: { !prefs.mute.contains(key) },
                            set: { on in if on { prefs.mute.removeAll { $0 == key } } else { prefs.mute.append(key) } }
                        ))
                    }
                }
                Section {
                    Toggle("夜间静音", isOn: Binding(get: { prefs.quiet != nil }, set: { prefs.quiet = $0 ? [23, 8] : nil }))
                    if prefs.quiet != nil {
                        hour("从", 0)
                        hour("到", 1)
                    }
                }
                Section { Toggle("每天 9 点推送昨日用量", isOn: $prefs.daily) }
            }
            .navigationTitle("通知设置").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成", systemImage: "checkmark") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
        .onDisappear { Task { await store.save(prefs) } }
    }

    private func hour(_ name: String, _ index: Int) -> some View {
        Picker(name, selection: Binding(get: { prefs.quiet?[index] ?? 0 }, set: { prefs.quiet?[index] = $0 })) {
            ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
        }
    }
}
