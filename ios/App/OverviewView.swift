import SwiftUI

struct OverviewView: View {
    @Environment(Store.self) private var store
    @Namespace private var zoom
    #if DEBUG
    @State private var path = UserDefaults.standard.string(forKey: "host").map { [$0] } ?? []
    #else
    @State private var path: [String] = []
    #endif

    var body: some View {
        let issues = store.snapshot?.issues(at: .now) ?? []
        let level = issues.first?.level
        NavigationStack(path: $path) {
            PageScroll(aurora: Aurora(level: level)) { snapshot in
                Hero(issues: issues, snapshot: snapshot, confirmed: store.confirmed)
                HStack(alignment: .top, spacing: 12) {
                    ForEach(snapshot.hosts) { host in
                        NavigationLink(value: host.id) {
                            HostCard(host: host, snapshot: snapshot, confirmed: store.confirmed)
                        }
                        .buttonStyle(Press())
                        .matchedTransitionSource(id: host.id, in: zoom)
                    }
                }
                Services(snapshot: snapshot, confirmed: store.confirmed)
                if let usage = snapshot.usage {
                    Button { store.page = .usage } label: { TodayCard(period: usage.today) }.buttonStyle(Press())
                }
                ForEach(snapshot.quotaGroups(at: .now)) { group in
                    QuotaCard(group: group, bill: snapshot.bills?.sub(forQuota: group.total))
                        .opacity(snapshot.quotasStale ? 0.4 : 1)
                }
            }
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { id in
                HostDetailView(id: id).navigationTransition(.zoom(sourceID: id, in: zoom))
            }
        }
    }
}

/// 按下时轻微缩小。
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1).animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

private struct Hero: View {
    let issues: [Issue]
    let snapshot: Snapshot
    let confirmed: Bool

    var body: some View {
        let level = issues.first?.level
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(issues.isEmpty ? "一切正常" : "\(issues.count) 项要留意")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                Spacer()
                Text(moment(snapshot.now, from: .now)).font(.system(size: 14, weight: .medium)).monospacedDigit()
                    .foregroundStyle(confirmed ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
            }
            Pulse(color: level.color, flat: snapshot.hosts.allSatisfy { !$0.online(in: snapshot) }).frame(height: 74).padding(.horizontal, -16)
            ForEach(issues.prefix(4)) { issue in
                HStack(spacing: 10) {
                    Circle().fill(Optional(issue.level).color).frame(width: 8, height: 8)
                    Text(issue.title).font(.system(size: 15, weight: .semibold))
                    Spacer(minLength: 8)
                    Text(issue.detail).font(.system(size: 14)).monospacedDigit().foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.top, 12).padding(.bottom, 6)
    }
}

private struct HostCard: View {
    let host: Host
    let snapshot: Snapshot
    let confirmed: Bool

    var body: some View {
        let online = host.online(in: snapshot)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                HostLogo(host: host, snapshot: snapshot, size: 28, confirmed: confirmed)
                VStack(alignment: .leading, spacing: 0) {
                    Text(host.name).font(.system(size: 16, weight: .semibold))
                    if !online {
                        Text("离线 \(moment(host.at, from: snapshot.now))").font(.system(size: 12)).monospacedDigit().foregroundStyle(.red)
                    }
                }
                .lineLimit(1)
            }
            .frame(height: 32)
            Rings(host: host, size: 116, dim: !online).frame(maxWidth: .infinity)
            HStack(spacing: 0) {
                ForEach(host.metrics) { metric in
                    VStack(spacing: 2) {
                        Rolling(text: percent(metric.value)).font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(levelColor(metric.value))
                        HStack(spacing: 3) {
                            Circle().fill(Tone.metric(metric.name, metric.value)).frame(width: 5, height: 5)
                            Text(metric.name).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
            .opacity(online ? 1 : 0.35)
            Sparkline(values: snapshot.sparks?["host:\(host.id):cpu"] ?? [], color: Tone.cpu).frame(height: 30).opacity(online ? 1 : 0.35)
            if let net = host.net, net.count == 2 {
                VStack(alignment: .leading, spacing: 4) {
                    speed("arrow.down", net[0], Tone.down)
                    speed("arrow.up", net[1], Tone.up)
                }
                .opacity(online ? 1 : 0.35)
            }
        }
        .card(padding: 14)
    }

    private func speed(_ icon: String, _ value: Double, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold)).foregroundStyle(color)
            Rolling(text: rate(value)).font(.system(size: 13, weight: .medium, design: .rounded))
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(icon == "arrow.down" ? "下载" : "上传").accessibilityValue(rate(value))
    }
}

private struct TodayCard: View {
    let period: Usage.Period

    var body: some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                Text("今日 AI 用量").font(.system(size: 13)).foregroundStyle(.secondary)
                Rolling(text: dollars(period.cost)).font(.system(size: 28, weight: .bold, design: .rounded))
                Rolling(text: "\(compact(period.calls)) 次").font(.system(size: 13)).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            UsageBars(points: period.points, selected: .constant(nil)).frame(height: 62)
        }
        .card()
    }
}

private struct Services: View {
    let snapshot: Snapshot
    let confirmed: Bool

    var body: some View {
        let rows = snapshot.hosts.flatMap { host in (host.services ?? []).map { (host: host, service: $0, id: "service:\(host.id):\($0.name)") } }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(rows, id: \.id) { host, service, id in
                    let up = snapshot.uptime?[id]
                    let known = confirmed && host.online(in: snapshot)
                    HStack(spacing: 12) {
                        Logo(name: host.name, size: 22)
                            .overlay(alignment: .bottomTrailing) {
                                Circle().fill(!known ? .gray : service.ok ? Issue.Level?.none.color : .red).frame(width: 9, height: 9)
                                    .overlay { Circle().stroke(.background, lineWidth: 1.5) }.offset(x: 2, y: 2)
                            }
                        Text(service.name).font(.system(size: 15, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8).frame(width: 66, alignment: .leading)
                        UptimeStrip(hours: up?.hours ?? Array(repeating: nil, count: 24))
                        Text(up.map { ratio($0.ratio) } ?? "—").font(.system(size: 13, weight: .medium)).monospacedDigit()
                            .foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(service.ok ? "正常" : "挂了")
                }
            }
            .card()
        }
    }
}

/// 99.94%；不会把没到 100 的四舍五入成 100。
func ratio(_ value: Double) -> String {
    value >= 1 ? "100%" : String(format: "%.2f%%", min(99.99, value * 100))
}
