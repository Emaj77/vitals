import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(Store.self) private var store

    var body: some View {
        @Bindable var store = store
        TabView(selection: $store.page) {
            Tab("概览", systemImage: "waveform.path.ecg", value: .overview) { OverviewView() }
            Tab("用量", systemImage: "chart.bar.xaxis", value: .usage) { UsageView() }
            Tab("账本", systemImage: "creditcard", value: .bills) { BillsView() }
            Tab("动态", systemImage: "bell", value: .events) { EventsView() }
        }
        .onOpenURL { url in if let page = Store.Page(rawValue: url.host() ?? "") { store.page = page } }
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                await store.refresh()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .task { if !store.demo { await Push.enable() } }
    }
}

/// 各页共用的外壳：下拉刷新、首次加载和连不上的样子。
struct Page<Content: View>: View {
    @Environment(Store.self) private var store
    @ViewBuilder let content: (Snapshot) -> Content

    var body: some View {
        if let snapshot = store.snapshot {
            Scroller {
                if store.failed {
                    Label("连不上，数据停在 \(moment(snapshot.now, from: .now))", systemImage: "wifi.slash").font(.footnote).foregroundStyle(.orange)
                }
                content(snapshot)
            }
            .refreshable { await store.refresh() }
        } else if store.failed {
            ContentUnavailableView {
                Label("连不上", systemImage: "wifi.slash")
            } actions: {
                Button("重试") { Task { await store.refresh() } }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// 不用 List：它每露出一行都现场创建和测量，实测 7–26 毫秒，120Hz 屏上会掉帧。这些页面都不长，一次建好更顺。
struct Scroller<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 16) { content }.padding(.horizontal, 16).padding(.bottom, 24)
        }
        #if DEBUG
        .defaultScrollAnchor(ProcessInfo.processInfo.arguments.contains("-bottom") ? .bottom : .top)
        #endif
        .background(Color(.systemGroupedBackground))
    }
}

/// 系统分组样式的一组行，行间自动加分隔线。
struct Block<Content: View>: View {
    var title: String?
    @ViewBuilder let content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.headline).foregroundStyle(.secondary).padding(.leading, 16) }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        row.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 12)
                        if row.id != rows.last?.id { Divider().padding(.leading, 16) }
                    }
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
        }
    }
}

/// 可以点进去的一行，右侧带系统样式的箭头。
struct LinkRow<Content: View>: View {
    let route: Route
    @ViewBuilder let content: Content

    var body: some View {
        NavigationLink(value: route) {
            HStack(spacing: 10) {
                content
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
