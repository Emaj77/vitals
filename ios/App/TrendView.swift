import SwiftUI

struct TrendLine: Identifiable {
    enum Kind {
        case percent(Color)
        /// 历史里存的是已用，画成剩余。
        case left
        case rate(Color)
    }

    let id, label: String
    let kind: Kind
}

/// 24 小时 / 7 天曲线页。本机有上次的曲线就先画出来，再用新的替换。
struct TrendPage<Header: View>: View {
    @Environment(Store.self) private var store
    let key: String
    let lines: [TrendLine]
    @ViewBuilder let header: Header

    @State private var hours = 24
    @State private var history: History?
    @State private var shownHours = 24
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                Picker("时段", selection: $hours) {
                    Text("24 小时").tag(24)
                    Text("7 天").tag(168)
                }
                .pickerStyle(.segmented)
                if failed { Label("连不上", systemImage: "wifi.slash").font(.footnote).foregroundStyle(.orange) }
                ForEach(lines) { line in
                    TrendCard(line: line, points: history?.series[line.id], hours: shownHours)
                }
            }
            .padding(16)
        }
        #if DEBUG
        .defaultScrollAnchor(ProcessInfo.processInfo.arguments.contains("-bottom") ? .bottom : .top)
        #endif
        .frame(maxWidth: .infinity)
        .background { Aurora(tint: Tone.cpu) }
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task(id: hours) {
            if let cached = store.cachedHistory(key: key, hours: hours) { show(cached, hours) }
            await load()
        }
    }

    private func show(_ new: History, _ span: Int) {
        history = new
        shownHours = span
    }

    private func load() async {
        let span = hours
        do {
            let fresh = try await store.history(key: key, hours: span)
            guard !Task.isCancelled, span == hours else { return }
            show(fresh, span)
            failed = false
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            if span == hours { failed = true }
        }
    }
}

private struct TrendCard: View {
    let line: TrendLine
    let points: [[Double]]?
    let hours: Int
    @State private var picked: Date?

    var body: some View {
        let samples = samples
        let active = picked.flatMap { date in samples.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) } }
        let shown = active ?? samples.last
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(line.label).font(.system(size: 16, weight: .semibold))
                Spacer(minLength: 8)
                if let active { Text(stamp(active.date)).font(.footnote).foregroundStyle(.secondary) }
                if let shown {
                    Text(text(shown.value)).font(.system(size: 17, weight: .bold, design: .rounded)).foregroundStyle(level(shown.value))
                }
            }
            .monospacedDigit().lineLimit(1)
            if points == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 130)
            } else if samples.isEmpty {
                Text("还没有数据").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 130)
            } else {
                LineChart(samples: samples, active: active, start: start, end: end, top: top(samples), gap: hours == 24 ? 900 : 5400, color: color)
                    .frame(height: 112)
                    .overlay { GeometryReader { geo in
                        Color.clear.contentShape(.rect).gesture(Scrub { x in
                            picked = x.map { start.addingTimeInterval(end.timeIntervalSince(start) * min(1, max(0, $0 / geo.size.width))) }
                        })
                    } }
                    .sensoryFeedback(.selection, trigger: active?.date)
                HStack {
                    ForEach(0..<5) { i in
                        Text(tick(start.addingTimeInterval(Double(i) * Double(hours) * 900)))
                        if i < 4 { Spacer(minLength: 0) }
                    }
                }
                .font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private var samples: [LineChart.Sample] {
        (points ?? []).compactMap { pair in
            guard pair.count >= 2 else { return nil }
            let value = if case .left = line.kind { 100 - pair[1] } else { pair[1] }
            return .init(date: Date(timeIntervalSince1970: pair[0]), value: value)
        }
    }

    private var end: Date { .now }
    private var start: Date { end.addingTimeInterval(-Double(hours) * 3600) }

    private var color: Color {
        switch line.kind {
        case .percent(let color), .rate(let color): color
        case .left: .blue
        }
    }

    private func top(_ samples: [LineChart.Sample]) -> Double {
        if case .rate = line.kind { max(1024, (samples.map(\.value).max() ?? 0) * 1.1) } else { 100 }
    }

    private func text(_ value: Double) -> String {
        if case .rate = line.kind { rate(value) } else { percent(value) }
    }

    private func level(_ value: Double) -> Color {
        switch line.kind {
        case .percent: levelColor(value)
        case .left: levelColor(100 - value)
        case .rate: .primary
        }
    }

    private func tick(_ date: Date) -> String { hours == 24 ? clock(date) : day(date) }
    private func stamp(_ date: Date) -> String { hours == 24 ? clock(date) : "\(day(date)) \(clock(date))" }

    private func day(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(c.month!)/\(c.day!)"
    }
}

/// 直接画路径。系统图表库给每个点建一个标记，一页五条线要上千个，打开时明显卡。
struct LineChart: View {
    struct Sample {
        let date: Date
        let value: Double
    }

    let samples: [Sample]
    let active: Sample?
    let start, end: Date
    let top: Double
    /// 相邻两点超过这个秒数就断开，表示那段没有数据。
    let gap: TimeInterval
    let color: Color

    var body: some View {
        Canvas { canvas, size in
            let span = end.timeIntervalSince(start)
            func place(_ sample: Sample) -> CGPoint {
                CGPoint(x: size.width * sample.date.timeIntervalSince(start) / span, y: 4 + (size.height - 5) * (1 - min(1, max(0, sample.value / top))))
            }
            for level in [0, 0.5, 1.0] {
                let y = 4 + (size.height - 5) * level
                canvas.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) },
                              with: .color(.primary.opacity(0.08)), style: .init(lineWidth: 1, dash: [3, 4]))
            }
            var line = Path(), area = Path(), dots = Path()
            var first = CGPoint.zero, last = CGPoint.zero, count = 0, previous: Date?
            func close() {
                if count > 1 {
                    area.addLine(to: CGPoint(x: last.x, y: size.height))
                    area.addLine(to: CGPoint(x: first.x, y: size.height))
                    area.closeSubpath()
                } else if count == 1 {
                    dots.addEllipse(in: CGRect(x: last.x - 2, y: last.y - 2, width: 4, height: 4))
                }
            }
            for sample in samples where sample.date >= start {
                let point = place(sample)
                if let previous, sample.date.timeIntervalSince(previous) <= gap {
                    line.addLine(to: point)
                    area.addLine(to: point)
                    count += 1
                } else {
                    close()
                    line.move(to: point)
                    area.move(to: point)
                    first = point
                    count = 1
                }
                last = point
                previous = sample.date
            }
            close()
            canvas.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.38), color.opacity(0.02)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            canvas.stroke(line, with: .color(color.opacity(0.25)), style: .init(lineWidth: 6, lineCap: .round, lineJoin: .round))
            canvas.stroke(line, with: .color(color), style: .init(lineWidth: 2, lineCap: .round, lineJoin: .round))
            canvas.fill(dots, with: .color(color))
            if let active {
                let point = place(active)
                canvas.stroke(Path { $0.move(to: CGPoint(x: point.x, y: 0)); $0.addLine(to: CGPoint(x: point.x, y: size.height)) }, with: .color(.primary.opacity(0.35)), lineWidth: 1)
                canvas.fill(Path(ellipseIn: CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10)), with: .color(.white))
                canvas.fill(Path(ellipseIn: CGRect(x: point.x - 3.5, y: point.y - 3.5, width: 7, height: 7)), with: .color(color))
            }
        }
        .accessibilityHidden(true)
    }
}
