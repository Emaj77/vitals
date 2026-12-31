import Foundation

struct Snapshot: Codable, Sendable {
    let now: Date
    let hosts: [Host]
    let quotas: [Quota]
    let quotasAt: Date?

    /// 额度由 Mac mini 上报，它掉线后额度就是旧的。
    var quotasStale: Bool { quotasAt.map { now.timeIntervalSince($0) > Host.offlineAfter } ?? true }

    /// 最接近用满的排前面。
    func quotasByPressure(at date: Date) -> [Quota] {
        quotas.sorted { $0.tightest(at: date).used(at: date) > $1.tightest(at: date).used(at: date) }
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

struct Quota: Codable, Sendable, Identifiable {
    let name: String
    var windows: [Window]
    var id: String { name }

    struct Window: Codable, Sendable, Identifiable {
        let name: String
        let used: Double
        let resetsAt: Date?
        /// 按近期速度，重置前会用完的时间。
        var fullAt: Date?
        var id: String { name }

        /// 过了重置时间还没拿到新数据时，按已重置算。
        func used(at date: Date) -> Double {
            if let resetsAt, resetsAt <= date { 0 } else { used }
        }
    }

    /// 最早会用完的窗口。
    func running(at date: Date) -> Window? {
        windows.filter { $0.fullAt.map { $0 > date } ?? false && $0.resetsAt.map { $0 > date } ?? true }.min { $0.fullAt! < $1.fullAt! }
    }

    func tightest(at date: Date) -> Window {
        windows.max { $0.used(at: date) < $1.used(at: date) } ?? Window(name: "", used: 0, resetsAt: nil)
    }
}

/// 名称 -> [[epoch 秒, 百分比], ...]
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

    private static func send(_ path: String, query: [URLQueryItem] = [], body: Data? = nil) async throws -> Data {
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
        return Snapshot(
            now: now,
            hosts: [
                Host(id: "macmini", name: "Mac mini", at: now, cpu: 9, mem: 64, disk: 72, uptime: 197_000, services: [.init(name: "Magpie", ok: true), .init(name: "Calends", ok: !vpsOffline)]),
                Host(id: "vps", name: "VPS", at: now.addingTimeInterval(vpsOffline ? -5400 : 0), cpu: 4, mem: 43, disk: 37, uptime: 176_000),
            ],
            quotas: [
                q("Claude", [("5h", 34, 3), ("7d", 72, 30)]),
                q("ChatGPT", [("5h", 96, 1), ("7d", 32, 150)]),
                opencode,
                q("WorkBuddy", [("积分", 6, 28)]),
            ],
            quotasAt: now
        )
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
        return History(series: ["cpu": wave(35, 25), "mem": wave(72, 6)])
    }
}
#endif
