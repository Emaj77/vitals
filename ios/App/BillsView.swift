import SwiftUI
import WidgetKit

struct BillsView: View {
    @Environment(\.scenePhase) private var phase
    private let preview: Bills?
    @State private var bills: Bills?
    @State private var known: Bool
    @State private var failed = false

    init(preview: Bills? = nil) {
        self.preview = preview
        _bills = State(initialValue: preview ?? API.cachedBills)
        _known = State(initialValue: preview != nil || API.hasCachedBills)
    }

    var body: some View {
        NavigationStack { content.toolbarVisibility(.hidden, for: .navigationBar) }
            .task(id: phase) {
                guard preview == nil, phase == .active else { return }
                await load()
            }
    }

    @ViewBuilder private var content: some View {
        ScrollView {
            if let bills {
                VStack(spacing: 14) {
                    summary(bills)
                    let upcoming = bills.upcoming(from: today)
                    if !upcoming.isEmpty { upcomingCard(upcoming, currency: bills.currency) }
                    if !bills.subs.isEmpty { subsCard(bills) }
                }
                .padding(16)
            } else if known {
                ContentUnavailableView("还没有账本数据", systemImage: "creditcard")
                    .padding(.top, 160)
            } else if failed {
                ContentUnavailableView("连不上", systemImage: "wifi.slash", description: Text("下拉重试"))
                    .padding(.top, 160)
            } else {
                ProgressView().padding(.top, 240)
            }
        }
        .frame(maxWidth: .infinity)
        .background(Color(.systemGroupedBackground))
        .refreshable {
            guard preview == nil else { return }
            await load()
        }
    }

    private func summary(_ bills: Bills) -> some View {
        HStack(alignment: .top, spacing: 18) {
            period("本月", bills.month, currency: bills.currency)
            period("今年", bills.year, currency: bills.currency)
        }
        .card()
    }

    private func period(_ title: String, _ totals: Bills.Totals?, currency: String) -> some View {
        let progress: Double = {
            guard let total = totals?.total, total > 0 else { return 0 }
            return (totals?.paid ?? 0) / total * 100
        }()
        return VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 14)).foregroundStyle(.secondary)
            Text(totals?.total.map { money($0, currency) } ?? "—")
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            BillsBar(value: progress, height: 5)
            if let pending = totals?.pending, pending > 0 {
                Text("待扣 \(money(pending, currency))")
                    .font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func upcomingCard(_ upcoming: [Bills.Upcoming], currency: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("即将续费").font(.system(size: 16, weight: .semibold))
            ForEach(upcoming.prefix(6)) { item in
                HStack(spacing: 12) {
                    Logo(name: item.name, size: 30, contains: true)
                    Text(item.name).font(.system(size: 16, weight: .medium)).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(relativeDate(item.date, from: today))
                        .font(.system(size: 14))
                        .foregroundStyle(daysUntil(item.date, from: today) <= 3 ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    Text(item.amountText(currency: currency))
                        .font(.system(size: 16, weight: .semibold)).monospacedDigit()
                }
            }
        }
        .card()
    }

    private func subsCard(_ bills: Bills) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("全部订阅").font(.system(size: 16, weight: .semibold))
            ForEach(bills.subs) { sub in
                HStack(spacing: 12) {
                    Logo(name: sub.name, size: 30, contains: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sub.name).font(.system(size: 16, weight: .medium)).lineLimit(1)
                        Text(sub.cycle.isEmpty ? money(sub.price, sub.currency) : "\(money(sub.price, sub.currency)) / \(sub.cycle)")
                            .font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if let monthly = sub.monthly {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(money(monthly, bills.currency))
                                .font(.system(size: 16, weight: .semibold)).monospacedDigit()
                            Text("/月").font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                    }
                }
                .opacity(sub.status == "paused" ? 0.4 : 1)
            }
        }
        .card()
    }

    private var today: Date { Calendar.current.startOfDay(for: .now) }

    private func load() async {
        do {
            let fresh = try await API.bills()
            bills = fresh
            known = true
            failed = false
            WidgetCenter.shared.reloadTimelines(ofKind: "bills")
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            failed = true
        }
    }
}
