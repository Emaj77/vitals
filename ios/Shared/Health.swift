import Foundation

/// 当前需要留意的事，概览顶部和 Siri 共用。
struct Issue: Sendable, Identifiable {
    enum Level: Int, Sendable { case warn = 1, bad }

    let title: String
    var detail = ""
    let level: Level
    /// 用来取品牌标志。
    let source: String
    var id: String { title }
}

extension Snapshot {
    func issues(at date: Date) -> [Issue] {
        var out: [Issue] = []
        for host in hosts {
            guard host.online(in: self) else {
                out.append(Issue(title: "\(host.name) 离线", detail: moment(host.at, from: date), level: .bad, source: host.name))
                continue
            }
            for service in host.services ?? [] where !service.ok {
                out.append(Issue(title: "\(service.name) 挂了", level: .bad, source: service.name))
            }
            if host.disk >= 90 { out.append(Issue(title: "\(host.name) 磁盘 \(percent(host.disk))", level: host.disk >= 95 ? .bad : .warn, source: host.name)) }
            if host.mem >= 90 { out.append(Issue(title: "\(host.name) 内存 \(percent(host.mem))", level: .warn, source: host.name)) }
        }
        guard !quotasStale else { return out.sorted { $0.level.rawValue > $1.level.rawValue } }
        for group in quotaGroups(at: date) {
            let left = group.total.tightest(at: date).left(at: date).rounded()
            guard left <= 5 else { continue }
            // 恢复时间取最早能再用的那个账号
            let back = group.accounts.compactMap { account in
                account.windows.filter { $0.part != true && $0.left(at: date).rounded() <= 5 }.compactMap(\.resetsAt).max()
            }.min()
            out.append(Issue(title: "\(group.name) \(left == 0 ? "额度用完" : "仅剩 \(percent(left))")",
                             detail: back.map { "\(moment($0, from: date)) 恢复" } ?? "", level: .warn, source: group.name))
        }
        return out.sorted { $0.level.rawValue > $1.level.rawValue }
    }
}

private let chinese = Locale(identifier: "zh_Hans_CN")

/// 16.3亿、8,371。
func compact(_ value: Int) -> String {
    value < 10_000 ? value.formatted(.number.locale(chinese))
        : value.formatted(.number.notation(.compactName).precision(.significantDigits(3)).locale(chinese))
}

/// AI 用量一律按美元 API 价。
func dollars(_ value: Double) -> String {
    "$" + value.formatted(.number.precision(.fractionLength(value >= 1000 ? 0 : 2)).locale(chinese))
}

/// 最小单位 KB，免得网速低时单位跳来跳去。
func bytes(_ value: Double) -> String {
    var value = value / 1024, unit = 0
    while value >= 1000, unit < 3 { value /= 1024; unit += 1 }
    return String(format: value < 100 ? "%.1f %@" : "%.0f %@", value, ["KB", "MB", "GB", "TB"][unit])
}

func rate(_ value: Double) -> String { bytes(value) + "/s" }

func duration(_ seconds: Double) -> String {
    let hours = Int(seconds / 3600)
    return hours >= 24 ? "\(hours / 24) 天 \(hours % 24) 小时" : hours > 0 ? "\(hours) 小时" : "\(Int(seconds / 60)) 分钟"
}
