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

    var metrics: [Metric] { [Metric(name: "CPU", value: cpu), Metric(name: "内存", value: mem), Metric(name: "磁盘", value: disk)] }
    var highest: Metric { metrics.max { $0.value < $1.value }! }

    func online(in snapshot: Snapshot) -> Bool { snapshot.now.timeIntervalSince(at) < Self.offlineAfter }
}

struct Metric: Sendable, Identifiable {
    let name: String
    let value: Double
    var id: String { name }
}

struct Quota: Codable, Sendable, Identifiable {
    let name: String
    let windows: [Window]
    var id: String { name }

    struct Window: Codable, Sendable, Identifiable {
        let name: String
        let used: Double
        let resetsAt: Date?
        var id: String { name }

        /// 过了重置时间还没拿到新数据时，按已重置算。
        func used(at date: Date) -> Double {
            if let resetsAt, resetsAt <= date { 0 } else { used }
        }
    }

    func tightest(at date: Date) -> Window {
        windows.max { $0.used(at: date) < $1.used(at: date) } ?? Window(name: "", used: 0, resetsAt: nil)
    }
}

enum API {
    private static let cacheKey = "snapshot"

    static func fetch() async throws -> Snapshot {
        let info = Bundle.main.infoDictionary!
        var request = URLRequest(url: URL(string: "https://\(info["VitalsHost"] as! String)/status")!)
        request.setValue("Bearer \(info["VitalsReadToken"] as! String)", forHTTPHeaderField: "Authorization")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let snapshot = try decode(data)
        UserDefaults.standard.set(data, forKey: cacheKey)
        return snapshot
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
        return Snapshot(
            now: now,
            hosts: [
                Host(id: "macmini", name: "Mac mini", at: now, cpu: 9, mem: 64, disk: 72, uptime: 197_000),
                Host(id: "vps", name: "VPS", at: now.addingTimeInterval(vpsOffline ? -5400 : 0), cpu: 4, mem: 43, disk: 37, uptime: 176_000),
            ],
            quotas: [
                q("Claude", [("5h", 34, 3), ("7d", 72, 30)]),
                q("ChatGPT", [("5h", 96, 1), ("7d", 32, 150)]),
                q("OpenCode Go", [("5h", 4, 4), ("7d", 55, 110), ("30d", 83, 370)]),
                q("WorkBuddy", [("积分", 6, 28)]),
            ],
            quotasAt: now
        )
    }
}
