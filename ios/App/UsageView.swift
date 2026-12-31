import SwiftUI

struct UsageView: View {
    @State private var month = false

    var body: some View {
            Page { snapshot in
                if let usage = snapshot.usage {
                    Picker("时段", selection: $month) {
                        Text("今天").tag(false)
                        Text("30 天").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if let period = month ? usage.month : usage.today {
                        Block { UsageChart(period: period, month: month).id(month) }
                        facts(period)
                        ranking("模型", period.models)
                        ranking("客户端", period.agents)
                    }
                } else {
                    ContentUnavailableView("还没有用量数据", systemImage: "chart.bar.xaxis")
                }
            }
    }

    private func facts(_ period: Usage.Period) -> some View {
        Block {
            LabeledContent("Tokens", value: compact(period.tokens))
            LabeledContent("输出", value: compact(period.output))
            if let hit = period.hit { LabeledContent("缓存命中", value: String(format: "%.1f%%", hit * 100)) }
            if let ttft = period.ttft { LabeledContent("首字延迟", value: String(format: "%.1f 秒", ttft / 1000)) }
            if let speed = period.speed { LabeledContent("速度", value: "\(Int(speed.rounded())) tok/s") }
            if period.calls > 0 { LabeledContent("失败", value: String(format: "%.1f%%", 100 * Double(period.errors) / Double(period.calls))) }
        }
        .monospacedDigit()
    }

    @ViewBuilder private func ranking(_ title: String, _ rows: [Usage.Row]) -> some View {
        if !rows.isEmpty {
            Block(title) {
                ForEach(rows) { row in
                    HStack(spacing: 12) {
                        Logo(name: row.name, size: 28, contains: true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.name)
                            Text("\(compact(row.calls)) 次").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Text(dollars(row.cost)).fontWeight(.medium)
                    }
                    .monospacedDigit().lineLimit(1)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// 选中状态只放在这里，左右滑动时不会重画整页。
private struct UsageChart: View {
    let period: Usage.Period
    let month: Bool
    @State private var picked: Int?

    var body: some View {
        let points = period.points
        let point = picked.flatMap { points.indices.contains($0) ? points[$0] : nil }
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(point.map { label($0.at) } ?? "按 API 价折算")
                    Spacer()
                    Text("\(compact(point?.calls ?? period.calls)) 次")
                }
                .font(.subheadline).foregroundStyle(.secondary)
                Text(dollars(point?.cost ?? period.cost)).font(.system(.largeTitle, design: .rounded, weight: .bold))
            }
            UsageBars(points: points, selected: picked).frame(height: 140)
                .overlay { ScrubArea { part in
                    let next = part.map { min(points.count - 1, Int($0 * Double(points.count))) }
                    if next != picked { picked = next }
                } }
                .sensoryFeedback(.selection, trigger: picked)
            HStack {
                ForEach(0..<5) { i in
                    if !points.isEmpty { Text(label(points[i * (points.count - 1) / 4].at)) }
                    if i < 4 { Spacer(minLength: 0) }
                }
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
        .monospacedDigit()
    }

    private func label(_ date: Date) -> String { month ? monthDay(date) : clock(date) }
}
