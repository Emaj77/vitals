import SwiftUI

/// 一个服务的额度，内容照 Magpie 概览：多个账号时先合计，再逐个列出。
struct QuotaBlock: View {
    @Environment(Store.self) private var store
    let group: QuotaGroup
    let bill: Bills.Sub?
    let stale: Bool

    var body: some View {
        Block {
            HStack(spacing: 10) {
                Logo(name: group.name, size: 28)
                Text(group.name).font(.headline)
                Spacer(minLength: 8)
                if let price { Text(price).font(.footnote).monospacedDigit().foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            if group.accounts.count > 1, group.total.account == nil {
                VStack(alignment: .leading, spacing: 10) {
                    Text("全部 \(group.accounts.count) 个账号").font(.subheadline).foregroundStyle(.secondary)
                    ForEach(group.total.windows) { WindowMeter(window: $0) }
                }
            }
            ForEach(group.accounts) { quota in
                LinkRow(route: .quota(quota.id)) { AccountQuota(quota: quota) }
                // 有窗口快用完、几小时内就恢复时，可以放到灵动岛倒计时
                if store.activities, let window = quota.windows.first(where: { $0.part != true && $0.left(at: .now) <= 5 }) {
                    ResetTimer(service: quota.name, window: window)
                }
            }
        }
        .opacity(stale ? 0.4 : 1)
    }

    private var price: String? {
        guard let bill else { return nil }
        let today = Calendar.current.startOfDay(for: .now)
        let price = money(bill.price, bill.currency)
        return bill.next.map { $0 >= today ? "\(price) · \(relativeDate($0, from: today))" : price } ?? price
    }
}

struct QuotaDetailView: View {
    @Environment(Store.self) private var store
    let id: String

    var body: some View {
        if let quota = store.snapshot?.quotas.first(where: { $0.id == id }) {
            TrendPage(key: "quota:\(id)", lines: quota.windows.map { .init(id: $0.name, label: $0.label, kind: .left) }) {
                Block { AccountQuota(quota: quota) }
            }
            .navigationTitle(quota.account ?? quota.name)
        }
    }
}

private struct AccountQuota: View {
    let quota: Quota

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let account = quota.account { Text(account).font(.subheadline.weight(.medium)).lineLimit(1) }
            Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 12) {
                ForEach(Array(stride(from: 0, to: quota.windows.count, by: 2)), id: \.self) { i in
                    GridRow {
                        WindowMeter(window: quota.windows[i], detail: true).gridCellColumns(quota.windows.count == 1 ? 2 : 1)
                        if i + 1 < quota.windows.count { WindowMeter(window: quota.windows[i + 1], detail: true) }
                    }
                }
            }
            if let window = quota.running(at: .now) { RunsOut(window: window, date: .now).font(.footnote) }
        }
    }
}

/// 窗口名、剩余和进度条；detail 再加匀速刻度、重置时间和配速。
private struct WindowMeter: View {
    let window: Quota.Window
    var detail = false

    var body: some View {
        let now = Date.now
        let used = window.used(at: now), left = window.left(at: now)
        let even = detail ? window.evenLeft(at: now) : nil
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(window.label).foregroundStyle(.secondary).truncationMode(.middle)
                Spacer(minLength: 4)
                Text("剩余 \(percent(left))").fontWeight(.semibold).foregroundStyle(levelColor(used))
            }
            .font(.footnote)
            Bar(value: left, height: 5, color: quotaColor(used: used), mark: even)
            if detail {
                if let amount = window.amount, let limit = window.limit {
                    Text("\(Int(max(0, limit - amount))) / \(Int(limit))").font(.caption).foregroundStyle(.secondary)
                }
                footer(now, used: used, left: left, even: even).font(.caption).foregroundStyle(.secondary)
            }
        }
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func footer(_ now: Date, used: Double, left: Double, even: Double?) -> some View {
        if let reset = window.resetsAt, reset > now {
            HStack(spacing: 6) {
                Text("\(moment(reset, from: now)) 重置")
                if let even, used < 100 {
                    let pace = Int((left - even).rounded())
                    Text("配速 \(pace > 0 ? "+" : pace < 0 ? "−" : "±")\(abs(pace))%").foregroundStyle(pace < 0 ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                }
            }
        } else if used == 0 {
            Text("还没开始")
        }
    }
}
