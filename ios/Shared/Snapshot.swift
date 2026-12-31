import Foundation

struct Snapshot: Codable, Sendable {
    let now: Date
    let hosts: [Host]
    let quotas: [Quota]
    let quotasAt: Date?
    var usage: Usage?
    /// host:<id>:cpu -> 48 个半小时点，没数据的为 nil。
    var sparks: [String: [Double?]]?
    /// host:<id> 或 service:<主机>:<名称>。
    var uptime: [String: Uptime]?
    var bills: Bills?

    /// 额度由 Mac mini 上报，它掉线后额度就是旧的。
    var quotasStale: Bool { quotasAt.map { now.timeIntervalSince($0) > Host.offlineAfter } ?? true }

    /// 同一服务的账号归到一组，最接近用满的组排前面。
    func quotaGroups(at date: Date) -> [QuotaGroup] {
        Dictionary(grouping: quotas, by: \.name)
            .map { QuotaGroup(name: $0.key, accounts: $0.value, total: .total(of: $0.value, at: date)) }
            .sorted { ($1.total.tightest(at: date).used(at: date), $0.name) < ($0.total.tightest(at: date).used(at: date), $1.name) }
    }
}

struct Uptime: Codable, Sendable {
    /// 最近 24 小时，每格 0–1，没数据为 nil。
    let hours: [Double?]
    /// 30 天内的比例。
    let ratio: Double
}

/// Magpie 的 AI 用量，花费按 API 价折算，不是实际扣款。
struct Usage: Codable, Sendable {
    let today: Period
    let month: Period?

    struct Period: Codable, Sendable {
        let cost: Double
        let calls, errors, tokens, output: Int
        /// 缓存命中率 0–1。
        let hit: Double?
        /// 首字延迟，毫秒。
        let ttft: Double?
        /// 每秒输出 token。
        let speed: Double?
        let points: [Point]
        let models, agents: [Row]
    }

    struct Point: Codable, Sendable {
        let at: Date
        let cost: Double
        let calls, tokens: Int
    }

    struct Row: Codable, Sendable, Identifiable {
        let name: String
        let cost: Double
        let calls, tokens: Int
        var id: String { name }
    }
}

struct Host: Codable, Sendable, Identifiable {
    static let offlineAfter: TimeInterval = 5 * 60

    let id: String
    let name: String
    let at: Date
    let cpu: Double
    let mem: Double
    let disk: Double
    let uptime: Double
    var services: [Service]?
    var swap: Double?
    var load: Double?
    var cores: Int?
    var memTotal, diskFree, diskTotal: Double?
    /// 下载、上传，字节/秒。
    var net: [Double]?
    var top: [Process]?

    struct Process: Codable, Sendable {
        let name: String
        /// 整机占比。
        let cpu: Double
        let mem: Double
    }

    var metrics: [Metric] { [Metric(name: "CPU", value: cpu), Metric(name: "内存", value: mem), Metric(name: "磁盘", value: disk)] }
    var highest: Metric { metrics.max { $0.value < $1.value }! }

    struct Service: Codable, Sendable, Identifiable {
        let name: String
        let ok: Bool
        var id: String { name }
    }

    var servicesOK: Bool { services?.allSatisfy(\.ok) ?? true }

    func online(in snapshot: Snapshot) -> Bool { snapshot.now.timeIntervalSince(at) < Self.offlineAfter }
}

struct Metric: Sendable, Identifiable {
    let name: String
    let value: Double
    var id: String { name }
}

struct QuotaGroup: Sendable, Identifiable {
    let name: String
    let accounts: [Quota]
    /// 各账号合在一起还剩多少；只有一个账号时就是它自己。
    let total: Quota
    var id: String { name }
}

struct Quota: Codable, Sendable, Identifiable {
    let name: String
    var windows: [Window]
    var plan: String?
    /// 同一服务有多个账号时才有。
    var account: String?
    var key: String?
    var id: String { key ?? name }

    enum CodingKeys: String, CodingKey {
        case name, windows, plan, account, key = "id"
    }

    /// 与 Magpie 概览同口径：同档套餐取平均。套餐不同没法平均，用余量最多的账号代表。
    static func total(of accounts: [Quota], at date: Date) -> Quota {
        guard accounts.count > 1 else { return accounts[0] }
        let roomiest = accounts.min { $0.tightest(at: date).used(at: date) < $1.tightest(at: date).used(at: date) }!
        guard Set(accounts.map(\.plan)).count == 1 else { return roomiest }
        let windows = roomiest.windows.compactMap { window -> Window? in
            let used = accounts.compactMap { $0.spendable(window.name, at: date) }
            guard used.count > 1 else { return nil }
            return Window(name: window.name, used: used.reduce(0, +) / Double(used.count), resetsAt: nil)
        }
        return windows.isEmpty ? roomiest : Quota(name: roomiest.name, windows: windows, plan: roomiest.plan)
    }

    /// 某窗口的已用比例；被更晚重置且已用满的窗口卡住时，剩下的也用不了，按用满算。
    private func spendable(_ name: String, at date: Date) -> Double? {
        guard let window = windows.first(where: { $0.name == name }) else { return nil }
        let held = windows.contains { $0.part != true && $0.used(at: date) >= 100 && ($0.resetsAt ?? .distantFuture) > (window.resetsAt ?? .distantPast) }
        return held ? 100 : window.used(at: date)
    }

    struct Window: Codable, Sendable, Identifiable {
        let name: String
        let used: Double
        let resetsAt: Date?
        /// 按近期速度，重置前会用完的时间。
        var fullAt: Date?
        /// 按数量计的额度（积分）才有。
        var amount: Double?
        var limit: Double?
        /// 只管某个模型的额度，用完了不代表整个账号用完。
        var part: Bool?
        var id: String { name }

        var label: String { ["5h": "5 小时", "7d": "7 天", "30d": "本月"][name] ?? name }

        func left(at date: Date) -> Double { max(0, 100 - used(at: date)) }

        /// 匀速使用时此刻应剩的比例。月度按自然月往前推，和 Magpie 一致。
        func evenLeft(at date: Date) -> Double? {
            guard let resetsAt, resetsAt > date else { return nil }
            let start = switch name {
            case "5h": resetsAt.addingTimeInterval(-5 * 3600)
            case "7d": resetsAt.addingTimeInterval(-7 * 86400)
            default: Calendar.current.date(byAdding: .month, value: -1, to: resetsAt)!
            }
            guard start <= date else { return nil }
            return 100 * resetsAt.timeIntervalSince(date) / resetsAt.timeIntervalSince(start)
        }

        /// 过了重置时间还没拿到新数据时，按已重置算。
        func used(at date: Date) -> Double {
            if let resetsAt, resetsAt <= date { 0 } else { used }
        }
    }

    /// 最早会用完的窗口。
    func running(at date: Date) -> Window? {
        // 已有窗口用完时，别的窗口不会再涨
        guard tightest(at: date).used(at: date) < 100 else { return nil }
        return windows.filter { $0.fullAt.map { $0 > date } ?? false && $0.resetsAt.map { $0 > date } ?? true }.min { $0.fullAt! < $1.fullAt! }
    }

    func tightest(at date: Date) -> Window {
        let whole = windows.filter { $0.part != true }
        return (whole.isEmpty ? windows : whole).max { $0.used(at: date) < $1.used(at: date) } ?? Window(name: "", used: 0, resetsAt: nil)
    }
}

/// 名称 -> [[epoch 秒, 值], ...]，网速是字节/秒，其余是百分比。
struct History: Codable, Sendable {
    let series: [String: [[Double]]]
}

enum API {
    private static let cacheKey = "snapshot"

    static func fetch() async throws -> Snapshot {
        let data = try await send("/status")
        let snapshot = try decode(data)
        UserDefaults.standard.set(data, forKey: cacheKey)
        return snapshot
    }

    static func history(key: String, hours: Int) async throws -> History {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-trend") { return .sample(hours: hours) }
        #endif
        let data = try await send("/history", query: [.init(name: "key", value: key), .init(name: "hours", value: "\(hours)")])
        return try JSONDecoder().decode(History.self, from: data)
    }

    /// 登记推送令牌，返回后端是否已能推送。
    static func register(token: Data, kind: String) async throws -> Bool {
        struct Device: Encodable { let token, kind: String; let sandbox: Bool }
        struct Reply: Decodable { let push: Bool }
        let device = Device(token: token.map { String(format: "%02x", $0) }.joined(), kind: kind, sandbox: sandbox)
        return try JSONDecoder().decode(Reply.self, from: await send("/devices", body: JSONEncoder().encode(device))).push
    }

    /// 开发签名的包只能走 Apple 的测试推送通道。
    private static var sandbox: Bool {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let text = (try? Data(contentsOf: url)).map({ String(decoding: $0, as: UTF8.self) }) else { return false }
        return text.contains(#/<key>aps-environment</key>\s*<string>development/#)
    }

    static func send(_ path: String, query: [URLQueryItem] = [], body: Data? = nil) async throws -> Data {
        let info = Bundle.main.infoDictionary!
        var url = URLComponents(string: "https://\(info["VitalsHost"] as! String)\(path)")!
        if !query.isEmpty { url.queryItems = query }
        var request = URLRequest(url: url.url!)
        request.setValue("Bearer \(info["VitalsReadToken"] as! String)", forHTTPHeaderField: "Authorization")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    static var cached: Snapshot? {
        UserDefaults.standard.data(forKey: cacheKey).flatMap { try? decode($0) }
    }

    private static func decode(_ data: Data) throws -> Snapshot {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(Snapshot.self, from: data)
    }
}

extension Snapshot {
    static func sample(vpsOffline: Bool = false, now: Date = .now) -> Snapshot {
        func q(_ name: String, _ windows: [(String, Double, Double)]) -> Quota {
            Quota(name: name, windows: windows.map { .init(name: $0.0, used: $0.1, resetsAt: now.addingTimeInterval($0.2 * 3600)) })
        }
        var opencode = q("OpenCode Go", [("5h", 4, 4), ("7d", 55, 110), ("30d", 83, 370)])
        opencode.windows[2].fullAt = now.addingTimeInterval(190 * 3600)
        (opencode.key, opencode.account) = ("OpenCode Go#1", "work")
        var empty = q("OpenCode Go", [("5h", 62, 3), ("7d", 87, 80), ("30d", 100, 350)])
        (empty.key, empty.account) = ("OpenCode Go#2", "home")
        return Snapshot(
            now: now,
            hosts: [
                Host(id: "macmini", name: "Mac mini", at: now, cpu: 19, mem: 64, disk: 72, uptime: 197_000, services: [.init(name: "Magpie", ok: true), .init(name: "Calends", ok: !vpsOffline)],
                     swap: 22, load: 3.1, cores: 12, memTotal: 17_179_869_184, diskFree: 68e9, diskTotal: 245e9, net: [1_840_000, 212_000],
                     top: [.init(name: "WindowServer", cpu: 4.1, mem: 7.1e7), .init(name: "Xcode", cpu: 2.7, mem: 1.9e9), .init(name: "magpie", cpu: 1.7, mem: 4.7e8)]),
                Host(id: "vps", name: "VPS", at: now.addingTimeInterval(vpsOffline ? -5400 : 0), cpu: 4, mem: 43, disk: 37, uptime: 176_000,
                     swap: 8, load: 0.12, cores: 2, memTotal: 1_992_294_400, diskFree: 26e9, diskTotal: 40e9, net: [14_200, 22_800],
                     top: [.init(name: "dockerd", cpu: 0.4, mem: 3.6e7)]),
            ],
            quotas: [
                q("Claude", [("5h", 34, 3), ("7d", 72, 30)]),
                q("ChatGPT", [("5h", 96, 1), ("7d", 32, 150)]),
                empty, opencode,
                q("WorkBuddy", [("积分", 6, 28)]),
            ],
            quotasAt: now,
            usage: .sample(now: now),
            sparks: Dictionary(uniqueKeysWithValues: [("macmini:cpu", 22.0), ("macmini:mem", 64), ("vps:cpu", 6), ("vps:mem", 43)].map { key, base in
                ("host:\(key)", (0..<48).map { base * (1 + 0.45 * sin(Double($0) / 3.5) + 0.2 * sin(Double($0) * 1.7)) })
            }),
            uptime: [
                "host:macmini": .init(hours: Array(repeating: 1, count: 24), ratio: 1),
                "host:vps": .init(hours: (0..<24).map { $0 == 15 ? 0.6 : 1 }, ratio: 0.9994),
                "service:macmini:Magpie": .init(hours: Array(repeating: 1, count: 24), ratio: 1),
                "service:macmini:Calends": .init(hours: (0..<24).map { $0 < 4 ? nil : $0 > 22 && vpsOffline ? 0.2 : 1 }, ratio: 0.997),
            ],
            bills: .sample(now: now)
        )
    }
}

extension Usage {
    static func sample(now: Date) -> Usage {
        func period(_ count: Int, _ step: Double, _ start: Date, _ scale: Double) -> Period {
            let points = (0..<count).map { i in
                let v = max(0, scale * (0.6 + 0.5 * sin(Double(i) / 2.3) + 0.3 * sin(Double(i) * 1.9)))
                return Point(at: start.addingTimeInterval(Double(i) * step), cost: v, calls: Int(v * 40), tokens: Int(v * 9e6))
            }
            let cost = points.map(\.cost).reduce(0, +)
            func rows(_ names: [String]) -> [Row] {
                names.enumerated().map { Row(name: $1, cost: cost * [0.58, 0.26, 0.11, 0.05][$0], calls: 4000 / ($0 + 1), tokens: 400_000_000 / ($0 + 1)) }
            }
            return Period(cost: cost, calls: points.map(\.calls).reduce(0, +), errors: 12, tokens: points.map(\.tokens).reduce(0, +), output: 8_700_000,
                          hit: 0.976, ttft: 3028, speed: 198.6, points: points,
                          models: rows(["Claude Opus 5.6", "GPT-6.3 Astra", "DeepSeek V4.1 Flash", "Gemini 4"]), agents: rows(["Claude Code", "Codex", "Pi"]))
        }
        let day = Calendar.current.startOfDay(for: now)
        return Usage(today: period(24, 3600, day, 7), month: period(30, 86400, day.addingTimeInterval(-29 * 86400), 110))
    }
}

#if DEBUG
extension History {
    /// 中间缺一段，看掉线时的断线效果。
    static func sample(hours: Int) -> History {
        let step = hours == 24 ? 300.0 : 1800.0, now = Date.now.timeIntervalSince1970
        func wave(_ base: Double, _ swing: Double) -> [[Double]] {
            stride(from: now - Double(hours) * 3600, to: now, by: step).enumerated()
                .filter { !(90..<115).contains($0.offset) }
                .map { [$0.element, base + swing * sin(Double($0.offset) / 14) + swing * 0.3 * sin(Double($0.offset) / 3)] }
        }
        return History(series: ["cpu": wave(35, 25), "mem": wave(72, 6), "disk": wave(72, 1), "rx": wave(1.4e6, 9e5), "tx": wave(3e5, 2e5), "5h": wave(40, 30), "7d": wave(50, 9), "30d": wave(80, 3)])
    }
}
#endif
