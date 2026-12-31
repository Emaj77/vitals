import SwiftUI
import WidgetKit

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
                VStack(spacing: 14) {
                    ForEach(snapshot.hosts) { host in
                        NavigationLink {
                            TrendView(title: host.name, key: "host:\(host.id)", names: [("cpu", "CPU"), ("mem", "内存"), ("disk", "磁盘")])
                        } label: {
                            VStack(alignment: .leading, spacing: 16) {
                                HostBlock(host: host, snapshot: snapshot, size: 24)
                                if let services = host.services, !services.isEmpty { ServiceGrid(services: services, online: host.online(in: snapshot)) }
                            }
                            .card()
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(snapshot.quotasByPressure(at: .now)) { quota in
                        NavigationLink {
                            TrendView(title: quota.name, key: "quota:\(quota.name)", names: quota.windows.map { ($0.name, $0.name) })
                        } label: {
                        HStack(spacing: 18) {
                            LogoRing(name: quota.name, value: quota.tightest(at: .now).used(at: .now), size: 68)
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(quota.name).font(.system(size: 18, weight: .semibold)).lineLimit(1)
                                    if let bills, let sub = bills.sub(forQuota: quota) {
                                        let today = Calendar.current.startOfDay(for: .now)
                                        let price = money(sub.price, sub.currency)
                                        Text(sub.next.map { $0 >= today ? "\(price) · \(relativeDate($0, from: today))" : price } ?? price)
                                            .font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                                ForEach(quota.windows) { WindowRow(window: $0, date: .now, size: 14) }
                                if let window = quota.running(at: .now) { RunsOut(window: window, date: .now).font(.system(size: 14)) }
                            }
                        }
                        .opacity(snapshot.quotasStale ? 0.4 : 1)
                        .card()
                        }
                        .buttonStyle(.plain)
                    }
                    Text(failed ? "连不上，数据停在 \(moment(snapshot.now, from: .now))" : clock(snapshot.now))
                        .font(.footnote).monospacedDigit()
                        .foregroundStyle(failed ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                        .padding(.top, 6)
                }
                .padding(16)
                // 缓存只是占位，拿到新数据前不能看起来像现状
                .opacity(Date.now.timeIntervalSince(snapshot.now) > 120 ? 0.35 : 1)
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
        do {
            let fresh = try await API.fetch()
            snapshot = fresh
            failed = false
            await Alerts.check(fresh)
            WidgetCenter.shared.reloadAllTimelines()
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            failed = true
        }
        do {
            let fresh = try await API.bills()
            if fresh?.at != bills?.at { WidgetCenter.shared.reloadTimelines(ofKind: "bills") }
            bills = fresh
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
        }
    }
}

private struct ServiceGrid: View {
    let services: [Host.Service]
    let online: Bool

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), alignment: .leading)], alignment: .leading, spacing: 8) {
            ForEach(services) { service in
                HStack(spacing: 6) {
                    Circle().fill(service.ok ? .green : .red).frame(width: 7, height: 7)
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
