import SwiftUI

struct BillsView: View {
    var body: some View {
            Page { snapshot in
                if let bills = snapshot.bills {
                    let today = Calendar.current.startOfDay(for: .now)
                    Block {
                        HStack(alignment: .top, spacing: 18) {
                            period("本月", bills.month, currency: bills.currency)
                            period("今年", bills.year, currency: bills.currency)
                        }
                    }
                    let upcoming = bills.upcoming(from: today)
                    if !upcoming.isEmpty {
                        Block("即将续费") {
                            ForEach(upcoming.prefix(6)) { item in
                                row(item.name, detail: relativeDate(item.date, from: today), urgent: daysUntil(item.date, from: today) <= 3,
                                    amount: item.amountText(currency: bills.currency))
                            }
                        }
                    }
                    if !bills.subs.isEmpty {
                        Block("全部订阅") {
                            ForEach(bills.subs) { sub in
                                row(sub.name, detail: sub.cycle.isEmpty ? money(sub.price, sub.currency) : "\(money(sub.price, sub.currency)) / \(sub.cycle)",
                                    amount: sub.monthly.map { "\(money($0, bills.currency))/月" })
                                    .opacity(sub.status == "paused" ? 0.4 : 1)
                            }
                        }
                    }
                } else {
                    ContentUnavailableView("还没有账本数据", systemImage: "creditcard")
                }
            }
    }

    private func period(_ title: String, _ totals: Bills.Totals?, currency: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(totals?.total.map { money($0, currency) } ?? "—").font(.system(.title, design: .rounded, weight: .bold)).minimumScaleFactor(0.6)
            if let total = totals?.total, total > 0 { ProgressView(value: min(totals?.paid ?? 0, total), total: total).tint(.green) }
            if let pending = totals?.pending, pending > 0 { Text("待扣 \(money(pending, currency))").font(.footnote).foregroundStyle(.secondary) }
        }
        .monospacedDigit().lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ name: String, detail: String, urgent: Bool = false, amount: String?) -> some View {
        HStack(spacing: 12) {
            Logo(name: name, size: 28, contains: true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(detail).font(.footnote).foregroundStyle(urgent ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            }
            Spacer(minLength: 8)
            if let amount { Text(amount).fontWeight(.medium) }
        }
        .monospacedDigit().lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}
