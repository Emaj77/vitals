import SwiftUI

enum Route: Hashable {
    case host(String), quota(String)
}

struct OverviewView: View {
    @Environment(Store.self) private var store
    #if DEBUG
    @State private var path = UserDefaults.standard.string(forKey: "host").map { [Route.host($0)] } ?? []
    #else
    @State private var path: [Route] = []
    #endif

    var body: some View {
        NavigationStack(path: $path) {
            Page { snapshot in
                HStack(alignment: .firstTextBaseline) {
                    Text(store.issues.isEmpty ? "一切正常" : "\(store.issues.count) 项要留意").font(.largeTitle.bold())
                    Spacer()
                    Text(moment(snapshot.now, from: .now)).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                }
                .padding(.top, 8)
                if !store.issues.isEmpty {
                    Block { ForEach(store.issues) { IssueRow(issue: $0) } }
                }
                Block {
                    ForEach(snapshot.hosts) { host in
                        LinkRow(route: .host(host.id)) { HostRow(host: host, online: host.online(in: snapshot), confirmed: store.confirmed) }
                    }
                }
                if let usage = snapshot.usage {
                    Block { Button { store.page = .usage } label: { TodayRow(period: usage.today) }.buttonStyle(.plain) }
                }
                ForEach(store.groups) { QuotaBlock(group: $0, bill: snapshot.bills?.sub(forQuota: $0.total), stale: snapshot.quotasStale) }
                Block {
                    ForEach(store.services) { ServiceRow(service: $0, confirmed: store.confirmed) }
                }
            }
            // 系统大标题折叠一次要 10 毫秒左右，标题直接放在页面里
            .navigationTitle("概览").toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .host(let id): HostDetailView(id: id)
                case .quota(let id): QuotaDetailView(id: id)
                }
            }
        }
    }
}

private struct IssueRow: View {
    let issue: Issue

    var body: some View {
        LabeledContent {
            Text(issue.detail).monospacedDigit()
        } label: {
            Label(issue.title, systemImage: issue.level == .bad ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                .labelStyle(.titleAndIcon).symbolRenderingMode(.multicolor)
        }
    }
}

private struct HostRow: View {
    let host: Host
    let online: Bool
    let confirmed: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                StatusLogo(name: host.name, size: 30, color: !confirmed ? .gray : !online ? .red : host.servicesOK ? .green : .orange)
                Text(host.name).font(.headline).foregroundStyle(Color.primary)
                Spacer(minLength: 8)
                if !online {
                    Text("离线 \(moment(host.at, from: .now))").foregroundStyle(.red)
                } else if let net = host.net, net.count == 2 {
                    Text("\(Image(systemName: "arrow.down")) \(rate(net[0]))")
                    Text("\(Image(systemName: "arrow.up")) \(rate(net[1]))")
                }
            }
            .font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            HostGauges(host: host, online: online)
        }
    }
}

private struct TodayRow: View {
    let period: Usage.Period

    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text("今日 AI 用量").font(.subheadline).foregroundStyle(.secondary)
                Text(dollars(period.cost)).font(.title2.bold())
                Text("\(compact(period.calls)) 次").font(.footnote).foregroundStyle(.secondary)
            }
            .monospacedDigit().lineLimit(1)
            UsageBars(points: period.points).frame(height: 54)
        }
    }
}

private struct ServiceRow: View {
    let service: ServiceStatus
    let confirmed: Bool

    var body: some View {
        HStack(spacing: 12) {
            StatusLogo(name: service.host, size: 24, color: !confirmed || !service.online ? .gray : service.ok ? .green : .red)
            Text(service.name).lineLimit(1).frame(width: 78, alignment: .leading)
            UptimeStrip(hours: service.hours)
            Text(service.ratio.map(ratio) ?? "—").font(.footnote).monospacedDigit().foregroundStyle(.secondary).frame(width: 54, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(service.ok ? "正常" : "挂了")
    }
}

/// 99.94%；不会把没到 100 的四舍五入成 100。
func ratio(_ value: Double) -> String {
    value >= 1 ? "100%" : String(format: "%.2f%%", min(99.99, value * 100))
}
