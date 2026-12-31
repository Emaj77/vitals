import SwiftUI
import WidgetKit

/// GET /bills 返回的只读账本。
struct Bills: Codable, Sendable {
    struct Totals: Codable, Sendable {
        let total: Double?
        let paid: Double?
        let pending: Double?
    }

    struct Upcoming: Codable, Sendable, Identifiable {
        /// 同一订阅 30 天内可能扣多次，Identifiable 的 id 由订阅 id 和日期拼成。
        let subID: String
        let name: String
        let date: Date
        let price: Double
        let currency: String
        let amount: Double?
        var id: String { "\(subID)-\(dayString(date))" }

        private enum CodingKeys: String, CodingKey { case subID = "id", name, date, price, currency, amount }

        init(subID: String, name: String, date: Date, price: Double, currency: String, amount: Double?) {
            self.subID = subID
            self.name = name
            self.date = date
            self.price = price
            self.currency = currency
            self.amount = amount
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            subID = try c.decode(String.self, forKey: .subID)
            name = try c.decode(String.self, forKey: .name)
            date = try parseDay(c.decode(String.self, forKey: .date))
            price = try c.decode(Double.self, forKey: .price)
            currency = try c.decode(String.self, forKey: .currency)
            amount = try c.decodeIfPresent(Double.self, forKey: .amount)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(subID, forKey: .subID)
            try c.encode(name, forKey: .name)
            try c.encode(dayString(date), forKey: .date)
            try c.encode(price, forKey: .price)
            try c.encode(currency, forKey: .currency)
            try c.encodeIfPresent(amount, forKey: .amount)
        }
    }

    struct Sub: Codable, Sendable, Identifiable {
        let id: String
        let name: String
        let status: String
        let price: Double
        let currency: String
        let cycle: String
        let monthly: Double?
        let next: Date?

        private enum CodingKeys: String, CodingKey { case id, name, status, price, currency, cycle, monthly, next }

        init(id: String, name: String, status: String, price: Double, currency: String, cycle: String, monthly: Double?, next: Date?) {
            self.id = id
            self.name = name
            self.status = status
            self.price = price
            self.currency = currency
            self.cycle = cycle
            self.monthly = monthly
            self.next = next
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            name = try c.decode(String.self, forKey: .name)
            status = try c.decode(String.self, forKey: .status)
            price = try c.decode(Double.self, forKey: .price)
            currency = try c.decode(String.self, forKey: .currency)
            cycle = try c.decode(String.self, forKey: .cycle)
            monthly = try c.decodeIfPresent(Double.self, forKey: .monthly)
            next = try c.decodeIfPresent(String.self, forKey: .next).map(parseDay)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id)
            try c.encode(name, forKey: .name)
            try c.encode(status, forKey: .status)
            try c.encode(price, forKey: .price)
            try c.encode(currency, forKey: .currency)
            try c.encode(cycle, forKey: .cycle)
            try c.encodeIfPresent(monthly, forKey: .monthly)
            try c.encodeIfPresent(next.map(dayString), forKey: .next)
        }
    }

    let at: Date
    let today: Date
    let currency: String
    let month: Totals?
    let year: Totals?
    let upcoming: [Upcoming]
    let subs: [Sub]

    private enum CodingKeys: String, CodingKey { case at, today, currency, month, year, upcoming, subs }

    init(at: Date, today: Date, currency: String, month: Totals?, year: Totals?, upcoming: [Upcoming], subs: [Sub]) {
        self.at = at
        self.today = today
        self.currency = currency
        self.month = month
        self.year = year
        self.upcoming = upcoming
        self.subs = subs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        at = Date(timeIntervalSince1970: try c.decode(Double.self, forKey: .at))
        today = try parseDay(c.decode(String.self, forKey: .today))
        currency = try c.decode(String.self, forKey: .currency)
        month = try c.decodeIfPresent(Totals.self, forKey: .month)
        year = try c.decodeIfPresent(Totals.self, forKey: .year)
        upcoming = try c.decode([Upcoming].self, forKey: .upcoming)
        subs = try c.decode([Sub].self, forKey: .subs)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(at.timeIntervalSince1970, forKey: .at)
        try c.encode(dayString(today), forKey: .today)
        try c.encode(currency, forKey: .currency)
        try c.encodeIfPresent(month, forKey: .month)
        try c.encodeIfPresent(year, forKey: .year)
        try c.encode(upcoming, forKey: .upcoming)
        try c.encode(subs, forKey: .subs)
    }

    /// 早于今天的（缓存过夜）不再展示。
    func upcoming(from today: Date) -> [Upcoming] {
        let start = Calendar.current.startOfDay(for: today)
        return upcoming.filter { $0.date >= start }
    }

    /// 额度名第一个词出现在订阅名里就算同一个服务。
    func sub(forQuota quota: Quota) -> Sub? {
        guard let word = quota.name.split(separator: " ").first?.lowercased() else { return nil }
        return subs
            .filter { $0.status != "paused" && $0.name.lowercased().contains(word) }
            .min { ($0.next ?? .distantFuture) < ($1.next ?? .distantFuture) }
    }
}

extension Bills.Upcoming {
    /// 折合成本位币；没有汇率时退回原价原币种。
    func amountText(currency: String) -> String {
        if let amount { return money(amount, currency) }
        return money(price, self.currency)
    }
}

private func parseDay(_ text: String) throws -> Date {
    let parts = text.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3,
          let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else {
        throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "日期格式不是 yyyy-MM-dd"))
    }
    return date
}

private func dayString(_ date: Date) -> String {
    let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
}

/// 金额统一用系统 currency 格式：整数不带小数，否则保留两位。
func money(_ value: Double, _ currency: String) -> String {
    value.formatted(.currency(code: currency).precision(.fractionLength(value.rounded() == value ? 0 : 2)).presentation(.narrow))
}

/// 相差的自然日数。
func daysUntil(_ date: Date, from today: Date) -> Int {
    let calendar = Calendar.current
    return calendar.dateComponents([.day], from: calendar.startOfDay(for: today), to: calendar.startOfDay(for: date)).day ?? 0
}

/// 相对日期：今天 / 明天 / N 天后（≤7 天）/ 月/日。
func relativeDate(_ date: Date, from today: Date) -> String {
    let days = daysUntil(date, from: today)
    switch days {
    case 0: return "今天"
    case 1: return "明天"
    case 2...7: return "\(days) 天后"
    default:
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(c.month!)/\(c.day!)"
    }
}

/// 账本进度条固定绿色，不像额度那样到 80%/95% 变橙变红。
struct BillsBar: View {
    let value: Double
    var height: CGFloat = 4

    var body: some View {
        Capsule().fill(.primary.opacity(0.1))
            .overlay {
                GeometryReader { geo in
                    Capsule().fill(.green.gradient).widgetAccentable()
                        .frame(width: value <= 0 ? 0 : max(height, geo.size.width * min(value, 100) / 100))
                }
            }
            .frame(height: height)
            .accessibilityHidden(true)
    }
}

extension Bills {
    /// 预览数据，金额和日期都是编的。
    static func sample(now: Date = .now) -> Bills {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }

        let upcoming: [Upcoming] = [
            .init(subID: "s1", name: "Aurora Cloud", date: day(0), price: 9.99, currency: "USD", amount: 72.5),
            .init(subID: "s2", name: "Claude Pro", date: day(2), price: 19.9, currency: "USD", amount: 144.5),
            .init(subID: "s3", name: "ChatGPT Plus", date: day(3), price: 21.5, currency: "USD", amount: 156),
            .init(subID: "s4", name: "Pixel Vault", date: day(6), price: 12.5, currency: "USD", amount: nil),
            .init(subID: "s5", name: "OpenCode Go", date: day(9), price: 10, currency: "USD", amount: 72.5),
            .init(subID: "s6", name: "WorkBuddy", date: day(14), price: 15, currency: "USD", amount: 108),
        ]
        let subs: [Sub] = [
            .init(id: "s1", name: "Aurora Cloud", status: "active", price: 9.99, currency: "USD", cycle: "每月", monthly: 72.5, next: day(0)),
            .init(id: "s2", name: "Claude Pro", status: "active", price: 19.9, currency: "USD", cycle: "每月", monthly: 144.5, next: day(2)),
            .init(id: "s3", name: "ChatGPT Plus", status: "trial", price: 21.5, currency: "USD", cycle: "每月", monthly: 156, next: day(3)),
            .init(id: "s5", name: "OpenCode Go", status: "ending", price: 10, currency: "USD", cycle: "每月", monthly: 72.5, next: day(9)),
            .init(id: "s6", name: "WorkBuddy", status: "paused", price: 15, currency: "USD", cycle: "每月", monthly: 108, next: day(14)),
            .init(id: "s4", name: "Pixel Vault", status: "active", price: 12.5, currency: "USD", cycle: "每年", monthly: nil, next: nil),
        ]
        return Bills(
            at: now,
            today: today,
            currency: "CNY",
            month: .init(total: 520.5, paid: 320.5, pending: 200),
            year: .init(total: 6240, paid: 5900, pending: 340),
            upcoming: upcoming,
            subs: subs
        )
    }
}

extension API {
    private static let billsKey = "bills"
    private struct BillsReply: Decodable { let bills: Bills? }

    /// 账本还没有数据时返回 nil，请求失败才抛错。
    static func bills() async throws -> Bills? {
        let data = try await send("/bills")
        let reply = try JSONDecoder().decode(BillsReply.self, from: data)
        UserDefaults.standard.set(data, forKey: billsKey)
        return reply.bills
    }

    static var cachedBills: Bills? {
        guard let data = UserDefaults.standard.data(forKey: billsKey),
              let reply = try? JSONDecoder().decode(BillsReply.self, from: data) else { return nil }
        return reply.bills
    }

    /// 区分「缓存过、当时没有账本」和「从没缓存过」。
    static var hasCachedBills: Bool {
        UserDefaults.standard.data(forKey: billsKey) != nil
    }
}
