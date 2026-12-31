import SwiftUI

struct UsageView: View {
    @Environment(Store.self) private var store
    @State private var month = false
    @State private var picked: Int?

    var body: some View {
        PageScroll(aurora: Aurora(tint: Color(red: 0.36, green: 0.62, blue: 1.0))) { snapshot in
            if let usage = snapshot.usage {
                Picker("时段", selection: $month) {
                    Text("今天").tag(false)
                    Text("30 天").tag(true)
                }
                .pickerStyle(.segmented).padding(.top, 12)
                .onChange(of: month) { picked = nil }
                if let period = month ? usage.month : usage.today { page(period) }
            } else {
                ContentUnavailableView("还没有用量数据", systemImage: "chart.bar.xaxis").padding(.top, 160)
            }
        }
    }

    @ViewBuilder private func page(_ period: Usage.Period) -> some View {
        let point = picked.flatMap { period.points.indices.contains($0) ? period.points[$0] : nil }
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(point.map { label($0.at) } ?? "按 API 价折算").font(.system(size: 14)).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(compact(point?.calls ?? period.calls)) 次").font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary)
                }
                .monospacedDigit()
                Rolling(text: dollars(point?.cost ?? period.cost))
                    .font(.system(size: 52, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(usageGradient)
            }
            UsageBars(points: period.points, selected: $picked).frame(height: 150)
                .overlay { GeometryReader { geo in
                    Color.clear.contentShape(.rect).gesture(Scrub { x in
                        picked = x.map { min(period.points.count - 1, max(0, Int($0 / geo.size.width * CGFloat(period.points.count)))) }
                    })
                } }
                .sensoryFeedback(.selection, trigger: picked)
            HStack {
                ForEach(marks(period), id: \.self) { i in
                    Text(label(period.points[i].at))
                    if i != marks(period).last { Spacer(minLength: 0) }
                }
            }
            .font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
        }
        .card()

        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
            tile("Tokens", compact(period.tokens))
            tile("输出", compact(period.output))
            tile("缓存命中", period.hit.map { String(format: "%.1f%%", $0 * 100) })
            tile("首字延迟", period.ttft.map { String(format: "%.1f 秒", $0 / 1000) })
            tile("速度", period.speed.map { "\(Int($0.rounded())) tok/s" })
            tile("失败", period.calls > 0 ? String(format: "%.1f%%", 100 * Double(period.errors) / Double(period.calls)) : nil)
        }
        ranking("模型", period.models)
        ranking("客户端", period.agents)
    }

    private func marks(_ period: Usage.Period) -> [Int] {
        let last = period.points.count - 1
        return last < 4 ? Array(period.points.indices) : (0...4).map { $0 * last / 4 }
    }

    private func label(_ date: Date) -> String {
        if !month { return clock(date) }
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(c.month!)/\(c.day!)"
    }

    private func tile(_ name: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.system(size: 12)).foregroundStyle(.secondary)
            Rolling(text: value ?? "—").font(.system(size: 18, weight: .bold, design: .rounded))
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func ranking(_ title: String, _ rows: [Usage.Row]) -> some View {
        if !rows.isEmpty {
            let most = max(rows.map(\.cost).max() ?? 0, 0.01)
            VStack(alignment: .leading, spacing: 15) {
                Text(title).font(.system(size: 16, weight: .semibold))
                ForEach(rows) { row in
                    HStack(spacing: 12) {
                        Logo(name: row.name, size: 30, contains: true)
                        VStack(spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(row.name).font(.system(size: 15, weight: .medium))
                                Spacer(minLength: 8)
                                Text("\(compact(row.calls)) 次").font(.system(size: 12)).foregroundStyle(.secondary)
                                Text(dollars(row.cost)).font(.system(size: 15, weight: .semibold))
                            }
                            .monospacedDigit().lineLimit(1)
                            Bar(value: row.cost / most * 100, height: 4, color: Color(red: 0.42, green: 0.58, blue: 1.0))
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .card()
        }
    }
}
