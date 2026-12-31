import SwiftUI

struct HostDetailView: View {
    @Environment(Store.self) private var store
    let id: String

    var body: some View {
        if let snapshot = store.snapshot, let host = snapshot.hosts.first(where: { $0.id == id }) {
            TrendPage(key: "host:\(id)", lines: [
                .init(id: "cpu", label: "CPU", kind: .percent(Tone.cpu)),
                .init(id: "mem", label: "内存", kind: .percent(Tone.mem)),
                .init(id: "disk", label: "磁盘", kind: .percent(Tone.disk)),
                .init(id: "rx", label: "下载", kind: .rate(Tone.down)),
                .init(id: "tx", label: "上传", kind: .rate(Tone.up)),
            ]) {
                summary(host, snapshot)
                if let up = snapshot.uptime?["host:\(id)"] {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("在线率").font(.system(size: 16, weight: .semibold))
                            Spacer()
                            Text(ratio(up.ratio)).font(.system(size: 16, weight: .semibold, design: .rounded)).monospacedDigit()
                        }
                        UptimeStrip(hours: up.hours, height: 26)
                    }
                    .card()
                }
                if let top = host.top, !top.isEmpty { processes(top) }
            }
            .navigationTitle(host.name)
        }
    }

    private func summary(_ host: Host, _ snapshot: Snapshot) -> some View {
        let online = host.online(in: snapshot)
        return HStack(spacing: 22) {
            Rings(host: host, size: 128, dim: !online)
            VStack(alignment: .leading, spacing: 9) {
                fact(online ? "已运行" : "离线", online ? duration(host.uptime) : moment(host.at, from: snapshot.now))
                if let load = host.load, let cores = host.cores { fact("负载", "\(load.formatted(.number.precision(.fractionLength(2)))) / \(cores) 核") }
                if let total = host.memTotal { fact("内存", "\(bytes(total * host.mem / 100)) / \(bytes(total))") }
                if let swap = host.swap { fact("交换区", percent(swap)) }
                if let free = host.diskFree { fact("磁盘剩余", bytes(free)) }
            }
        }
        .card()
    }

    private func fact(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Text(value).fontWeight(.medium).monospacedDigit()
        }
        .font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.75)
        .accessibilityElement(children: .combine)
    }

    private func processes(_ top: [Host.Process]) -> some View {
        let most = max(1, top.map(\.cpu).max() ?? 1)
        return VStack(alignment: .leading, spacing: 13) {
            Text("进程").font(.system(size: 16, weight: .semibold))
            ForEach(Array(top.enumerated()), id: \.offset) { _, process in
                VStack(spacing: 5) {
                    HStack {
                        Text(process.name).fontWeight(.medium)
                        Spacer(minLength: 8)
                        Text(bytes(process.mem)).foregroundStyle(.secondary)
                        Text(String(format: "%.1f%%", process.cpu)).fontWeight(.semibold).frame(width: 52, alignment: .trailing)
                    }
                    .font(.system(size: 14)).monospacedDigit().lineLimit(1)
                    Bar(value: process.cpu / most * 100, height: 3, color: Tone.cpu)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }
}
