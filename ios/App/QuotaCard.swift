import SwiftUI

/// 一个服务的额度，版式照 Magpie 概览：多个账号时先合计，再逐个列出。
struct QuotaCard: View {
    let group: QuotaGroup
    let bill: Bills.Sub?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Logo(name: group.name, size: 30)
                Text(group.name).font(.system(size: 18, weight: .semibold))
                Spacer(minLength: 8)
                if let price {
                    Text(price).font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            if group.accounts.count > 1 {
                if group.total.account == nil { total.inset() }
                ForEach(group.accounts) { quota in
                    VStack(alignment: .leading, spacing: 12) {
                        trend(quota) { AccountQuota(quota: quota) }
                        timer(quota)
                    }
                    .inset()
                }
            } else {
                trend(group.total) { AccountQuota(quota: group.total) }
                timer(group.total)
            }
        }
        .card()
    }

    private var price: String? {
        guard let bill else { return nil }
        let today = Calendar.current.startOfDay(for: .now)
        let price = money(bill.price, bill.currency)
        return bill.next.map { $0 >= today ? "\(price) · \(relativeDate($0, from: today))" : price } ?? price
    }

    /// 有窗口快用完、几小时内就恢复时，可以放到灵动岛倒计时。
    @ViewBuilder private func timer(_ quota: Quota) -> some View {
        if let window = quota.windows.first(where: { $0.part != true && $0.left(at: .now) <= 5 }) { ResetTimer(service: quota.name, window: window) }
    }

    private var total: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("全部 \(group.accounts.count) 个账号").font(.system(size: 13)).foregroundStyle(.secondary)
            ForEach(group.total.windows) { WindowMeter(window: $0) }
        }
    }

    private func trend(_ quota: Quota, @ViewBuilder label: () -> some View) -> some View {
        NavigationLink {
            TrendPage(key: "quota:\(quota.id)", lines: quota.windows.map { .init(id: $0.name, label: $0.label, kind: .left) }) {}
                .navigationTitle(quota.account ?? quota.name)
        } label: {
            label().contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct AccountQuota: View {
    let quota: Quota

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let account = quota.account {
                Text(account).font(.system(size: 14, weight: .medium)).lineLimit(1)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 18, alignment: .top), count: min(2, quota.windows.count)), alignment: .leading, spacing: 14) {
                ForEach(quota.windows) { WindowMeter(window: $0, detail: true) }
            }
            if let window = quota.running(at: .now) { RunsOut(window: window, date: .now).font(.system(size: 13)) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 窗口名、剩余和进度条；detail 再加匀速刻度、重置时间和配速。
private struct WindowMeter: View {
    let window: Quota.Window
    var detail = false

    var body: some View {
        let used = window.used(at: .now), left = window.left(at: .now)
        let even = detail ? window.evenLeft(at: .now) : nil
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(window.label).foregroundStyle(.secondary).truncationMode(.middle)
                Spacer(minLength: 4)
                Text("剩余 \(percent(left))").fontWeight(.semibold).foregroundStyle(levelColor(used))
            }
            .font(.system(size: 14))
            Bar(value: left, height: 5, color: quotaColor(used: used), mark: even)
            if detail {
                Group {
                    if let amount = window.amount, let limit = window.limit {
                        Text("\(max(0, limit - amount).formatted(.number.precision(.fractionLength(0)))) / \(limit.formatted(.number.precision(.fractionLength(0))))")
                    }
                    HStack(spacing: 8) {
                        if let reset = window.resetsAt, reset > .now {
                            Text("\(moment(reset, from: .now)) 重置")
                            if let even, used < 100 {
                                let pace = Int((left - even).rounded())
                                Text("配速 \(pace > 0 ? "+" : pace < 0 ? "−" : "±")\(abs(pace))%")
                                    .foregroundStyle(pace < 0 ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                            }
                        } else if used == 0 {
                            Text("还没开始")
                        }
                    }
                }
                .font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        .accessibilityElement(children: .combine)
    }
}

private extension View {
    func inset() -> some View {
        padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.055), in: .rect(cornerRadius: 16, style: .continuous))
    }
}
