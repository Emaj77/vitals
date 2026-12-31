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
        .tabBarMinimizeBehavior(.onScrollDown)
        .sensoryFeedback(.selection, trigger: store.page)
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

/// 各页共用的外壳：背景、滚动、下拉刷新、首次加载和连不上的样子。
struct PageScroll<Content: View>: View {
    @Environment(Store.self) private var store
    let aurora: Aurora
    @ViewBuilder let content: (Snapshot) -> Content

    var body: some View {
        ScrollView {
            if let snapshot = store.snapshot {
                VStack(spacing: 14) {
                    if store.failed {
                        Label("连不上，数据停在 \(moment(snapshot.now, from: .now))", systemImage: "wifi.slash")
                            .font(.footnote).monospacedDigit().foregroundStyle(.orange)
                    }
                    content(snapshot)
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            } else if store.failed {
                ContentUnavailableView("连不上", systemImage: "wifi.slash", description: Text("下拉重试")).padding(.top, 160)
            } else {
                ProgressView().padding(.top, 240)
            }
        }
        #if DEBUG
        .defaultScrollAnchor(ProcessInfo.processInfo.arguments.contains("-bottom") ? .bottom : .top)
        #endif
        .frame(maxWidth: .infinity)
        .background { aurora }
        .refreshable { await store.refresh() }
    }
}
