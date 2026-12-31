import SwiftUI
import UserNotifications
import WidgetKit

struct ContentView: View {
    @Environment(\.scenePhase) private var phase
    @State private var snapshot = API.cached
    @State private var failed = false

    var body: some View {
        ScrollView {
            if let snapshot {
                VStack(spacing: 14) {
                    ForEach(snapshot.hosts) { host in
                        HostBlock(host: host, snapshot: snapshot, size: 24).card()
                    }
                    ForEach(snapshot.quotasByPressure(at: .now)) { quota in
                        HStack(spacing: 18) {
                            LogoRing(name: quota.name, value: quota.tightest(at: .now).used(at: .now), size: 68)
                            VStack(alignment: .leading, spacing: 8) {
                                Text(quota.name).font(.system(size: 18, weight: .semibold))
                                ForEach(quota.windows) { WindowRow(window: $0, date: .now, size: 14) }
                            }
                        }
                        .opacity(snapshot.quotasStale ? 0.4 : 1)
                        .card()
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
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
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
    }
}

private extension View {
    func card() -> some View {
        padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24, style: .continuous))
    }
}
