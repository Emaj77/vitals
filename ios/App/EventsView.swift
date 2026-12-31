import SwiftUI

struct EventsView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(Store.self) private var store
    @State private var settings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let feed = store.feed {
                    VStack(alignment: .leading, spacing: 14) {
                        if store.feedFailed { Label("连不上", systemImage: "wifi.slash").font(.footnote).foregroundStyle(.orange) }
                        if feed.events.isEmpty {
                            ContentUnavailableView("还没有动态", systemImage: "checkmark.circle").padding(.top, 140)
                        }
                        ForEach(days(feed.events), id: \.day) { day, events in
                            Text(title(day)).font(.system(size: 15, weight: .semibold)).foregroundStyle(.secondary).padding(.top, 6)
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(events) { row($0, last: $0.id == events.last?.id) }
                            }
                            .card()
                        }
                    }
                    .padding(16)
                } else if store.feedFailed {
                    ContentUnavailableView("连不上", systemImage: "wifi.slash", description: Text("下拉重试")).padding(.top, 160)
                } else {
                    ProgressView().padding(.top, 240)
                }
            }
            .frame(maxWidth: .infinity)
            .background { Aurora(tint: Color(red: 0.55, green: 0.42, blue: 1.0)) }
            .refreshable { await store.refreshFeed() }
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
        case 0: return "今天"
        case -1: return "昨天"
        default:
            let c = Calendar.current.dateComponents([.month, .day], from: day)
            return "\(c.month!)月\(c.day!)日"
        }
    }

    private func row(_ event: Feed.Event, last: Bool) -> some View {
        let color = (event.level == 0 ? nil : Issue.Level(rawValue: event.level)).color
        return HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon(event)).font(.system(size: 13, weight: .semibold)).foregroundStyle(color)
                .frame(width: 32, height: 32).background(color.opacity(0.16), in: .circle)
                .background(alignment: .top) {
                    if !last { Rectangle().fill(.primary.opacity(0.1)).frame(width: 1.5, height: 100).offset(y: 36) }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(.system(size: 15, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                if !event.body.isEmpty { Text(event.body).font(.system(size: 13)).foregroundStyle(.secondary) }
            }
            .padding(.top, 6)
            Spacer(minLength: 8)
            Text(clock(event.at)).font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary).padding(.top, 7)
        }
        .padding(.bottom, last ? 0 : 18)
        .clipped()
        .accessibilityElement(children: .combine)
    }

    private func icon(_ event: Feed.Event) -> String {
        if event.level == 0 { return "checkmark" }
        return switch event.key.prefix(while: { $0 != ":" }) {
        case "offline": "wifi.slash"
        case "service": "xmark.octagon"
        case "disk": "internaldrive"
        case "mem": "memorychip"
        case "quota": "gauge.with.dots.needle.100percent"
        case "renew": "creditcard"
        default: "bell"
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
