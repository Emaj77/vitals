import SwiftUI
import WidgetKit

struct BillsEntry: TimelineEntry {
    let date: Date
    let bills: Bills?
}

struct BillsWidgetView: View {
    let entry: BillsEntry
    let family: WidgetFamily

    var body: some View {
        if let bills = entry.bills {
            switch family {
            case .systemSmall: small(bills)
            case .systemMedium: medium(bills)
            case .accessoryRectangular: rectangular(bills)
            default: medium(bills)
            }
        } else {
            Text("还没有账本数据").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func dueStyle(_ item: Bills.Upcoming) -> AnyShapeStyle {
        daysUntil(item.date, from: entry.date) <= 3 ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary)
    }

    private func total(_ bills: Bills) -> String {
        bills.month?.total.map { money($0, bills.currency) } ?? "—"
    }

    private func small(_ bills: Bills) -> some View {
        let upcoming = bills.upcoming(from: entry.date)
        return VStack(alignment: .leading, spacing: 0) {
            Text("本月").font(.system(size: 12)).foregroundStyle(.secondary)
            Text(total(bills))
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 6)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(upcoming.prefix(3)) { item in
                    HStack(spacing: 5) {
                        Logo(name: item.name, size: 18, contains: true)
                        Text(item.name).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer(minLength: 4)
                        Text(relativeDate(item.date, from: entry.date))
                            .font(.system(size: 11)).foregroundStyle(dueStyle(item))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func medium(_ bills: Bills) -> some View {
        let upcoming = bills.upcoming(from: entry.date)
        return HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("本月").font(.system(size: 12)).foregroundStyle(.secondary)
                Text(total(bills))
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                if let pending = bills.month?.pending, pending > 0 {
                    Text("待扣 \(money(pending, bills.currency))")
                        .font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(width: 92, alignment: .leading)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(upcoming.prefix(4).enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Spacer(minLength: 0) }
                    HStack(spacing: 6) {
                        Logo(name: item.name, size: 22, contains: true)
                        Text(item.name).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75).layoutPriority(1)
                        Spacer(minLength: 2)
                        Text(relativeDate(item.date, from: entry.date))
                            .font(.system(size: 10)).foregroundStyle(dueStyle(item))
                        Text(item.amountText(currency: bills.currency))
                            .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func rectangular(_ bills: Bills) -> some View {
        let upcoming = bills.upcoming(from: entry.date)
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(upcoming.prefix(2)) { item in
                HStack(spacing: 5) {
                    Logo(name: item.name, size: 15, mono: true, contains: true)
                    Text(item.name).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(relativeDate(item.date, from: entry.date)).foregroundStyle(.secondary)
                }
            }
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
