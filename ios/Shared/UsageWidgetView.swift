import SwiftUI
import WidgetKit

struct UsageWidgetView: View {
    let usage: Usage?
    let family: WidgetFamily

    var body: some View {
        if let today = usage?.today {
            if family == .systemSmall {
                VStack(alignment: .leading, spacing: 8) {
                    figure(today)
                    UsageBars(points: today.points, selected: .constant(nil))
                }
            } else {
                HStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        figure(today)
                        UsageBars(points: today.points, selected: .constant(nil))
                    }
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(today.models.prefix(4)) { row in
                            HStack(spacing: 6) {
                                Logo(name: row.name, size: 20, contains: true)
                                Text(row.name).font(.system(size: 12, weight: .medium)).minimumScaleFactor(0.75)
                                Spacer(minLength: 2)
                                Text(dollars(row.cost)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                            }
                            .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        } else {
            Text("还没有用量数据").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func figure(_ today: Usage.Period) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("今日 AI").font(.system(size: 12)).foregroundStyle(.secondary)
            Text(dollars(today.cost)).font(.system(size: 26, weight: .bold, design: .rounded)).minimumScaleFactor(0.6)
            Text("\(compact(today.calls)) 次").font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .monospacedDigit().lineLimit(1)
    }
}
