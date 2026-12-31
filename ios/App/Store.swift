import SwiftUI

/// 全 App 共用一份数据：首页一次请求拿齐，曲线按需取并留在本机，再次打开直接显示。
@MainActor @Observable final class Store {
    enum Page: String { case overview, usage, bills, events }

    var page = Page.overview
    private(set) var snapshot: Snapshot?
    private(set) var failed = false
    private(set) var feed: Feed?
    private(set) var feedFailed = false
    @ObservationIgnored private var histories: [String: History] = [:]
    @ObservationIgnored private var warmed = false
    let demo: Bool

    init(demo: Bool = false, offline: Bool = false) {
        self.demo = demo
        snapshot = demo ? .sample(vpsOffline: offline) : API.cached
        feed = demo ? .sample : nil
    }

    /// 旧数据照常显示，只是状态点先用灰色。
    var confirmed: Bool { snapshot.map { Date.now.timeIntervalSince($0.now) <= 120 } ?? false }

    func refresh() async {
        guard !demo else { return }
        do {
            let fresh = try await API.fetch()
            withAnimation(.smooth(duration: 0.6)) { snapshot = fresh }
            failed = false
            await Alerts.check(fresh)
            warm(fresh)
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            failed = true
        }
    }

    /// 首页到手后顺手把主机曲线取好，点进去不用等。
    private func warm(_ snapshot: Snapshot) {
        guard !warmed else { return }
        warmed = true
        Task(priority: .utility) {
            for host in snapshot.hosts { _ = try? await history(key: "host:\(host.id)", hours: 24) }
        }
    }

    func cachedHistory(key: String, hours: Int) -> History? {
        let id = "\(key)|\(hours)"
        if let hit = histories[id] { return hit }
        guard let data = try? Data(contentsOf: Self.file(id)), let history = try? JSONDecoder().decode(History.self, from: data) else { return nil }
        histories[id] = history
        return history
    }

    func history(key: String, hours: Int) async throws -> History {
        #if DEBUG
        if demo { return .sample(hours: hours) }
        #endif
        let fresh = try await API.history(key: key, hours: hours)
        let id = "\(key)|\(hours)"
        histories[id] = fresh
        try? JSONEncoder().encode(fresh).write(to: Self.file(id), options: .atomic)
        return fresh
    }

    private static func file(_ id: String) -> URL {
        let name = id.map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
        return .cachesDirectory.appending(path: "history-\(name).json")
    }

    func refreshFeed() async {
        guard !demo else { return }
        do {
            feed = try await API.feed()
            feedFailed = false
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            feedFailed = true
        }
    }

    /// 先改界面，存不上就改回去。
    func save(_ prefs: Prefs) async {
        guard let old = feed?.prefs, old != prefs else { return }
        feed?.prefs = prefs
        if demo { return }
        do { try await API.save(prefs) } catch {
            feed?.prefs = old
            feedFailed = true
        }
    }
}

struct Prefs: Codable, Sendable, Equatable {
    var mute: [String]
    /// 开始、结束小时。
    var quiet: [Int]?
    var daily: Bool
}

struct Feed: Decodable, Sendable {
    let events: [Event]
    var prefs: Prefs

    struct Event: Decodable, Sendable, Identifiable {
        let at: Date
        let key: String
        /// 0 恢复，1 留意，2 严重。
        let level: Int
        let title, body: String
        var id: String { "\(at.timeIntervalSince1970)|\(key)" }
    }

    static var sample: Feed {
        func e(_ hours: Double, _ key: String, _ level: Int, _ title: String, _ body: String = "") -> Event {
            Event(at: .now.addingTimeInterval(-hours * 3600), key: key, level: level, title: title, body: body)
        }
        return Feed(events: [
            e(0.4, "quota:ChatGPT:5h", 2, "ChatGPT 5h 已用 100%"),
            e(2, "service:macmini:Calends", 0, "Calends 已恢复"),
            e(2.2, "service:macmini:Calends", 2, "Calends 挂了", "Mac mini"),
            e(26, "disk:macmini", 1, "Mac mini 磁盘 91%"),
            e(27, "renew:1", 1, "Claude Pro 明天续费", "¥144.50"),
            e(30, "offline:vps", 0, "VPS 恢复在线"),
            e(30.5, "offline:vps", 2, "VPS 离线"),
        ], prefs: Prefs(mute: ["mem"], quiet: [23, 8], daily: true))
    }
}

extension API {
    static func feed() async throws -> Feed {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(Feed.self, from: await send("/events"))
    }

    static func save(_ prefs: Prefs) async throws {
        _ = try await send("/prefs", body: JSONEncoder().encode(prefs))
    }
}
