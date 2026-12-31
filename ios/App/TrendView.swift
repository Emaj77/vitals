import Charts
import SwiftUI

struct TrendView: View {
    let title: String
    let key: String
    let names: [(id: String, label: String)]
    /// 额度画剩余走势，与卡片一致。
    var quota = false

    @State private var hours = 24
    @State private var loaded: Loaded?
    @State private var failed = false

    private struct Loaded {
        let hours: Int
        let history: History
        let end: Date
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Picker("时段", selection: $hours) {
                    Text("24 小时").tag(24)
                    Text("7 天").tag(168)
                }
                .pickerStyle(.segmented)

                if let loaded {
                    ForEach(names.indices, id: \.self) { index in
                        TrendCard(
                            label: names[index].label,
                            points: loaded.history.series[names[index].id] ?? [],
                            quota: quota,
                            hours: loaded.hours,
                            end: loaded.end
                        )
                    }
                    .opacity(failed ? 0.45 : 1)
                } else if failed {
                    ContentUnavailableView("连不上", systemImage: "wifi.slash")
                        .padding(.top, 160)
                } else {
                    ProgressView().padding(.top, 200)
                }
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity)
        .background(Color(.systemGroupedBackground))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task(id: hours) { await load() }
    }

    private func load() async {
        let requested = hours
        do {
            let history = try await API.history(key: key, hours: requested)
            guard !Task.isCancelled, requested == hours else { return }
            loaded = Loaded(hours: requested, history: history, end: .now)
            failed = false
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            guard requested == hours else { return }
            failed = true
        }
    }
}

private struct TrendCard: View {
    let label: String
    let points: [[Double]]
    let quota: Bool
    let hours: Int
    let end: Date

    @State private var selected: Date?

    private var tint: Color { quota ? .blue : .green }

    private struct Sample: Identifiable {
        let date: Date
        let value: Double
        var id: Double { date.timeIntervalSince1970 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 8)
                if let active {
                    if selected != nil {
                        Text(stamp(active.date))
                            .font(.footnote).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                    }
                    Text(percent(active.value))
                        .font(.system(size: 16, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(levelColor(quota ? 100 - active.value : active.value))
                }
            }
            if samples.isEmpty {
                Text("还没有数据")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120, alignment: .center)
            } else {
                chart
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24, style: .continuous))
    }

    private var chart: some View {
        Chart {
            ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                if segment.count > 1 {
                    ForEach(segment) { sample in
                        AreaMark(
                            x: .value("时间", sample.date),
                            y: .value("百分比", sample.value),
                            series: .value("段", index)
                        )
                        .foregroundStyle(tint.opacity(0.12))
                        .interpolationMethod(.linear)
                    }
                }
                ForEach(segment) { sample in
                    LineMark(
                        x: .value("时间", sample.date),
                        y: .value("百分比", sample.value),
                        series: .value("段", index)
                    )
                    .foregroundStyle(tint)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.linear)
                }
                // 单点画不出线段，用圆点表示
                if segment.count == 1, let only = segment.first {
                    PointMark(x: .value("时间", only.date), y: .value("百分比", only.value))
                        .foregroundStyle(tint)
                        .symbolSize(28)
                }
            }
            if selected != nil, let active {
                PointMark(x: .value("时间", active.date), y: .value("百分比", active.value))
                    .foregroundStyle(tint)
                    .symbolSize(56)
            }
        }
        .chartXScale(domain: windowStart...end)
        .chartYScale(domain: 0...100)
        .chartXAxis {
            AxisMarks(values: ticks) { value in
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(hours == 24 ? clock(date) : dayLabel(date))
                            .font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0, 50, 100]) { value in
                AxisGridLine().foregroundStyle(.secondary.opacity(0.2))
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text("\(Int(number))")
                            .font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
        }
        .chartXSelection(value: $selected)
        .frame(height: 120)
    }

    private var samples: [Sample] {
        points.compactMap { pair in
            guard pair.count >= 2 else { return nil }
            return Sample(date: Date(timeIntervalSince1970: pair[0]), value: quota ? 100 - pair[1] : pair[1])
        }
    }

    /// 相邻两点间隔超过 3 倍采样步长就分段，表示掉线期间没有数据。
    private var segments: [[Sample]] {
        let step: TimeInterval = hours == 24 ? 300 : 1800
        var result: [[Sample]] = []
        for sample in samples {
            if !result.isEmpty,
               let previous = result[result.count - 1].last,
               sample.date.timeIntervalSince(previous.date) <= step * 3 {
                result[result.count - 1].append(sample)
            } else {
                result.append([sample])
            }
        }
        return result
    }

    private var active: Sample? {
        guard let selected else { return samples.last }
        return samples.min { abs($0.date.timeIntervalSince(selected)) < abs($1.date.timeIntervalSince(selected)) }
    }

    private var windowStart: Date {
        end.addingTimeInterval(-Double(hours) * 3600)
    }

    private var ticks: [Date] {
        let gap: TimeInterval = hours == 24 ? 6 * 3600 : 48 * 3600
        var result: [Date] = []
        var date = windowStart
        while date <= end {
            result.append(date)
            date = date.addingTimeInterval(gap)
        }
        return result
    }

    private func dayLabel(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(c.month!)/\(c.day!)"
    }

    private func stamp(_ date: Date) -> String {
        hours == 24 ? clock(date) : "\(dayLabel(date)) \(clock(date))"
    }
}
