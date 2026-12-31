import SwiftUI
import WidgetKit

struct StatusEntry: TimelineEntry {
    let date: Date
    let snapshot: Snapshot?

    /// 超过一小时没拿到新数据。
    var stale: Bool { snapshot.map { date.timeIntervalSince($0.now) >= 3600 } ?? true }
}

/// 主屏小组件的底：很浅的上下渐变。
struct WidgetBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        LinearGradient(
            colors: scheme == .dark ? [Color(white: 0.15), Color(white: 0.07)] : [.white, Color(red: 0.94, green: 0.95, blue: 0.97)],
            startPoint: .top, endPoint: .bottom
        )
    }
}

struct StatusWidgetView<Refresh: View>: View {
    let entry: StatusEntry
    let family: WidgetFamily
    @ViewBuilder let refresh: Refresh

    var body: some View {
        if let snapshot = entry.snapshot {
            switch family {
            case .systemSmall: small(snapshot)
            case .systemLarge: large(snapshot)
            case .accessoryRectangular: rectangular(snapshot)
            case .accessoryCircular: circular(snapshot)
            case .accessoryInline: inline(snapshot)
            default: medium(snapshot)
            }
        } else {
            VStack(spacing: 8) {
                Text("连不上")
                refresh
            }
            .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func updatedColor() -> AnyShapeStyle { entry.stale ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary) }

    /// 每行三个：先主机（取最高的一项），再按紧张程度排额度。
    private func small(_ snapshot: Snapshot) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 10) {
            ForEach(snapshot.hosts.prefix(2)) { host in
                cell(host.name, value: host.online(in: snapshot) ? host.highest.value : nil)
            }
            ForEach(snapshot.quotaGroups(at: entry.date).map(\.total).prefix(4)) { quota in
                let used = quota.tightest(at: entry.date).used(at: entry.date)
                cell(quota.name, value: 100 - used, used: used)
                    .opacity(snapshot.quotasStale ? 0.4 : 1)
            }
        }
        .opacity(entry.stale ? 0.5 : 1)
    }

    /// 额度传 used：数字和环是剩余，颜色按已用。
    private func cell(_ name: String, value: Double?, used: Double? = nil) -> some View {
        VStack(spacing: 2) {
            LogoRing(name: name, value: value, size: 41, color: used.map(quotaColor))
            Text(value.map(percent) ?? "离线").font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit().foregroundStyle((used ?? value).map(levelColor) ?? .red).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private func medium(_ snapshot: Snapshot) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(snapshot.quotaGroups(at: entry.date).map(\.total).prefix(4)) { quota in
                    let window = quota.tightest(at: entry.date)
                    let used = window.used(at: entry.date)
                    VStack(spacing: 3) {
                        LogoRing(name: quota.name, value: 100 - used, size: 54, color: quotaColor(used: used))
                        HStack(spacing: 4) {
                            Text(window.name).font(.system(size: 11)).foregroundStyle(.secondary)
                            Text(percent(100 - used)).font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(levelColor(used))
                        }
                        .monospacedDigit().lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
            .opacity(snapshot.quotasStale ? 0.4 : 1)
            Spacer(minLength: 6)
            HStack(spacing: 10) {
                ForEach(snapshot.hosts) { compactHost($0, snapshot) }
                VStack(spacing: 3) {
                    refresh.font(.system(size: 12, weight: .semibold))
                    Text(moment(snapshot.now, from: entry.date)).font(.system(size: 9)).monospacedDigit().fixedSize()
                }
                .foregroundStyle(updatedColor())
            }
        }
    }

    private func compactHost(_ host: Host, _ snapshot: Snapshot) -> some View {
        HStack(spacing: 7) {
            HostLogo(host: host, snapshot: snapshot, size: 27)
            if host.online(in: snapshot) {
                HStack(spacing: 2) {
                    ForEach(host.metrics) { metric in
                        VStack(spacing: 0) {
                            Text(percent(metric.value)).font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit().foregroundStyle(levelColor(metric.value))
                            Text(metric.name).font(.system(size: 9)).foregroundStyle(.secondary)
                        }
                        .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                    }
                }
            } else {
                Text("离线 \(moment(host.at, from: snapshot.now))").font(.system(size: 12, weight: .semibold))
                    .monospacedDigit().foregroundStyle(.red).lineLimit(1)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func large(_ snapshot: Snapshot) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 22) {
                ForEach(snapshot.hosts) { HostBlock(host: $0, snapshot: snapshot, size: 15) }
            }
            Spacer(minLength: 10)
            ForEach(snapshot.quotaGroups(at: entry.date).map(\.total).prefix(5)) { quota in
                let used = quota.tightest(at: entry.date).used(at: entry.date)
                HStack(spacing: 12) {
                    LogoRing(name: quota.name, value: 100 - used, size: 40, color: quotaColor(used: used))
                    VStack(spacing: 3) {
                        ForEach(quota.windows.filter { $0.part != true }) { WindowRow(window: $0, date: entry.date) }
                        if let window = quota.running(at: entry.date) {
                            RunsOut(window: window, date: entry.date).font(.system(size: 11))
                        }
                    }
                }
                .opacity(snapshot.quotasStale ? 0.4 : 1)
                Spacer(minLength: 4)
            }
            HStack(spacing: 5) {
                Spacer()
                Text(moment(snapshot.now, from: entry.date)).monospacedDigit()
                refresh
            }
            .font(.system(size: 11)).foregroundStyle(updatedColor())
        }
    }

    private func rectangular(_ snapshot: Snapshot) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 10) {
                ForEach(snapshot.hosts) { host in
                    HStack(spacing: 3) {
                        Logo(name: host.name, size: 16, mono: true)
                        Image(systemName: host.online(in: snapshot) ? "checkmark" : "xmark").font(.system(size: 11, weight: .bold))
                    }
                }
            }
            let quotas = Array(snapshot.quotaGroups(at: entry.date).map(\.total).prefix(4))
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 2) {
                ForEach(Array(stride(from: 0, to: quotas.count, by: 2)), id: \.self) { start in
                    GridRow {
                        ForEach(quotas[start..<min(start + 2, quotas.count)]) { quota in
                            HStack(spacing: 4) {
                                Logo(name: quota.name, size: 15, mono: true)
                                Text(percent(quota.tightest(at: entry.date).left(at: entry.date))).monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
        .font(.system(size: 14, weight: .semibold, design: .rounded)).lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(entry.stale ? 0.5 : 1)
    }

    /// 锁屏时钟上方那一行：有事先说事，没事报最紧的额度。
    private func inline(_ snapshot: Snapshot) -> some View {
        let quota = snapshot.quotaGroups(at: entry.date).first
        return Text(snapshot.issues(at: entry.date).first?.title ?? quota.map { "\($0.name) \(percent($0.total.tightest(at: entry.date).left(at: entry.date)))" } ?? "一切正常")
    }

    @ViewBuilder private func circular(_ snapshot: Snapshot) -> some View {
        if let quota = snapshot.quotaGroups(at: entry.date).map(\.total).first {
            let left = quota.tightest(at: entry.date).left(at: entry.date)
            Gauge(value: left, in: 0...100) {
                Logo(name: quota.name, size: 13, mono: true)
            } currentValueLabel: {
                Text("\(Int(left.rounded()))")
            }
            .gaugeStyle(.accessoryCircular)
            .opacity(entry.stale ? 0.5 : 1)
        }
    }
}
