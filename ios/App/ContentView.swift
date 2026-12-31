import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            StatusView()
                .tabItem { Label("状态", systemImage: "waveform.path.ecg") }
            BillsView()
                .tabItem { Label("账本", systemImage: "creditcard") }
        }
    }
}

private struct StatusView: View {
    @Environment(\.scenePhase) private var phase
    @State private var snapshot = API.cached
    @State private var bills = API.cachedBills
    @State private var failed = false

    var body: some View {
        NavigationStack { list.toolbarVisibility(.hidden, for: .navigationBar) }
            .task(id: phase) {
                guard phase == .active else { return }
                while !Task.isCancelled {
                    await load()
                    try? await Task.sleep(for: .seconds(60))
                }
            }
            .task { await Push.enable() }
    }

    private var list: some View {
        ScrollView {
            if let snapshot {
                let confirmed = Date.now.timeIntervalSince(snapshot.now) <= 120
                VStack(spacing: 14) {
                    if failed {
                        Text("连不上，数据停在 \(moment(snapshot.now, from: .now))")
                            .font(.footnote).monospacedDigit().foregroundStyle(.orange)
                    }
                    ForEach(snapshot.hosts) { host in
                        NavigationLink {
                            TrendView(title: host.name, key: "host:\(host.id)", names: [("cpu", "CPU"), ("mem", "内存"), ("disk", "磁盘")])
                        } label: {
                            VStack(alignment: .leading, spacing: 16) {
                                HostBlock(host: host, snapshot: snapshot, size: 24, confirmed: confirmed)
                                if let services = host.services, !services.isEmpty { ServiceGrid(services: services, online: host.online(in: snapshot), confirmed: confirmed) }
                            }
                            .card()
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(snapshot.quotaGroups(at: .now)) { group in
                        QuotaCard(group: group, bill: bills?.sub(forQuota: group.total))
                            .opacity(snapshot.quotasStale ? 0.4 : 1)
                    }
                    if !failed {
                        Text(moment(snapshot.now, from: .now))
                            .font(.footnote).monospacedDigit().foregroundStyle(.secondary).padding(.top, 6)
                    }
                }
                .padding(16)
            } else if failed {
                ContentUnavailableView("连不上", systemImage: "wifi.slash", description: Text("下拉重试"))
                    .padding(.top, 160)
            } else {
                ProgressView().padding(.top, 240)
            }
        }
        .frame(maxWidth: .infinity)
        .background(Color(.systemGroupedBackground))
        .refreshable { await load() }
    }

    private func load() async {
        async let status: Void = loadStatus()
        async let ledger: Void = loadBills()
        _ = await (status, ledger)
    }

    private func loadStatus() async {
        do {
            let fresh = try await API.fetch()
            snapshot = fresh
            failed = false
            await Alerts.check(fresh)
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            failed = true
        }
    }

    private func loadBills() async {
        if let fresh = try? await API.bills() { bills = fresh }
    }
}

private struct ServiceGrid: View {
    let services: [Host.Service]
    let online: Bool
    let confirmed: Bool

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), alignment: .leading)], alignment: .leading, spacing: 8) {
            ForEach(services) { service in
                HStack(spacing: 6) {
                    Circle().fill(!confirmed ? .gray : service.ok ? .green : .red).frame(width: 7, height: 7)
                    Text(service.name).foregroundStyle(service.ok ? AnyShapeStyle(.primary) : AnyShapeStyle(.red)).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue(service.ok ? "正常" : "挂了")
            }
        }
        .font(.system(size: 14)).opacity(online ? 1 : 0.35)
    }
}

extension View {
    func card() -> some View {
        padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24, style: .continuous))
    }
}
