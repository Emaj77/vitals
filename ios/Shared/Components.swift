import SwiftUI
import WidgetKit

/// 文字平时用中性色，只有需要留意时才出现颜色。
func levelColor(_ value: Double) -> Color {
    let shown = value.rounded()
    return shown >= 95 ? .red : shown >= 80 ? .orange : .primary
}

/// 进度环和进度条平时是绿色。
func barColor(_ value: Double) -> Color {
    let level = levelColor(value)
    return level == .primary ? .green : level
}

/// 额度画的是剩余，平时蓝色，快用完时变色。
func quotaColor(used: Double) -> Color {
    let level = levelColor(used)
    return level == .primary ? .blue : level
}

func percent(_ value: Double) -> String { "\(Int(value.rounded()))%" }

func clock(_ date: Date) -> String {
    date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "en_GB")))
}

/// 24 小时内写时刻，更远写日期。
func moment(_ date: Date, from now: Date) -> String {
    if abs(date.timeIntervalSince(now)) < 86400 { return clock(date) }
    let c = Calendar.current.dateComponents([.month, .day], from: date)
    return "\(c.month!)/\(c.day!)"
}

/// 进度条，可带匀速刻度。
struct Bar: View {
    let value: Double
    var height: CGFloat = 4
    var color: Color?
    /// 竖线标在这个百分比处。
    var mark: Double?

    var body: some View {
        Capsule().fill(.primary.opacity(0.1))
            .overlay {
                GeometryReader { geo in
                    Capsule().fill((color ?? barColor(value)).gradient).widgetAccentable()
                        .frame(width: value <= 0 ? 0 : max(height, geo.size.width * min(value, 100) / 100))
                }
            }
            .overlay {
                if let mark {
                    GeometryReader { geo in
                        Capsule().fill(.primary.opacity(0.6)).frame(width: 1.5, height: height * 2.2)
                            .position(x: geo.size.width * mark / 100, y: geo.size.height / 2)
                    }
                }
            }
            .frame(height: height)
            .accessibilityHidden(true)
    }
}

/// 标志、名称、CPU、内存、磁盘。
struct HostBlock: View {
    let host: Host
    let snapshot: Snapshot
    var size: CGFloat = 15
    var confirmed = true

    var body: some View {
        let online = host.online(in: snapshot)
        VStack(alignment: .leading, spacing: size * 0.65) {
            HStack(spacing: size * 0.5) {
                HostLogo(host: host, snapshot: snapshot, size: size * 1.75, confirmed: confirmed)
                VStack(alignment: .leading, spacing: 0) {
                    Text(host.name).font(.system(size: size * 0.9, weight: .semibold))
                    if !online {
                        Text("离线 \(moment(host.at, from: snapshot.now))")
                            .font(.system(size: size * 0.72)).monospacedDigit().foregroundStyle(.red)
                    }
                }
                .lineLimit(1)
            }
            HStack(spacing: size * 0.6) {
                ForEach(host.metrics) { metric in
                    VStack(alignment: .leading, spacing: size * 0.14) {
                        Text(metric.name).font(.system(size: max(10, size * 0.62))).foregroundStyle(.secondary)
                        Text(percent(metric.value)).font(.system(size: size, weight: .semibold, design: .rounded))
                            .monospacedDigit().foregroundStyle(levelColor(metric.value))
                        Bar(value: metric.value, height: size * 0.25)
                    }
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
            .opacity(online ? 1 : 0.35)
        }
    }
}

/// 标志右下角带在线状态点。
struct HostLogo: View {
    let host: Host
    let snapshot: Snapshot
    let size: CGFloat
    /// 还没拿到新数据时状态点用灰色，不冒充现状。
    var confirmed = true

    var body: some View {
        let online = host.online(in: snapshot)
        let dot = size * 0.32
        Logo(name: host.name, size: size)
            .mask {
                Rectangle().overlay(alignment: .bottomTrailing) {
                    Circle().frame(width: dot * 1.45, height: dot * 1.45)
                        .offset(x: dot * 0.32, y: dot * 0.32).blendMode(.destinationOut)
                }
                .compositingGroup()
            }
            .overlay(alignment: .bottomTrailing) {
                Circle().fill(!confirmed ? .gray : !online ? .red : host.servicesOK ? .green : .orange).frame(width: dot, height: dot)
                    .offset(x: dot * 0.1, y: dot * 0.1)
                    .accessibilityLabel(!confirmed ? "更新中" : !online ? "离线" : host.servicesOK ? "在线" : "有服务挂了")
            }
    }
}

/// 小组件里的一个额度窗口：窗口名、进度、剩余、重置时间。
struct WindowRow: View {
    let window: Quota.Window
    let date: Date
    var size: CGFloat = 12

    var body: some View {
        let used = window.used(at: date)
        HStack(spacing: size * 0.6) {
            Text(window.name).foregroundStyle(.secondary).frame(width: size * 2.2, alignment: .leading)
            Bar(value: 100 - used, height: size / 3, color: quotaColor(used: used))
            Text(percent(window.left(at: date))).fontWeight(.semibold).foregroundStyle(levelColor(used)).frame(width: size * 3, alignment: .trailing)
            Text(window.resetsAt.flatMap { $0 > date ? moment($0, from: date) : nil } ?? "")
                .foregroundStyle(.secondary).frame(width: size * 3.1, alignment: .trailing)
        }
        .font(.system(size: size)).monospacedDigit().lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// 照近期速度会在重置前用完。
struct RunsOut: View {
    let window: Quota.Window
    let date: Date

    var body: some View {
        Text("\(window.label)预计 \(moment(window.fullAt!, from: date)) 用完")
            .monospacedDigit().foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
    }
}
