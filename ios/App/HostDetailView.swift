import SwiftUI

struct HostDetailView: View {
    @Environment(Store.self) private var store
    let id: String

    var body: some View {
        if let snapshot = store.snapshot, let host = snapshot.hosts.first(where: { $0.id == id }) {
            let online = host.online(in: snapshot)
            TrendPage(key: "host:\(id)", lines: [
                .init(id: "cpu", label: "CPU", kind: .percent(Tone.cpu)),
                .init(id: "mem", label: "内存", kind: .percent(Tone.mem)),
                .init(id: "disk", label: "磁盘", kind: .percent(Tone.disk)),
                .init(id: "rx", label: "下载", kind: .rate(Tone.down)),
                .init(id: "tx", label: "上传", kind: .rate(Tone.up)),
            ]) {
                Block {
                    HostGauges(host: host, online: online)
                    if online { LabeledContent("已运行", value: duration(host.uptime)) } else { LabeledContent("离线", value: moment(host.at, from: snapshot.now)) }
                    if let load = host.load, let cores = host.cores { LabeledContent("负载", value: String(format: "%.2f / %d 核", load, cores)) }
                    if let total = host.memTotal { LabeledContent("内存", value: "\(bytes(total * host.mem / 100)) / \(bytes(total))") }
                    if let swap = host.swap { LabeledContent("交换区", value: percent(swap)) }
                    if let free = host.diskFree { LabeledContent("磁盘剩余", value: bytes(free)) }
                    if let up = snapshot.uptime?["host:\(id)"] {
                        VStack(alignment: .leading, spacing: 8) {
                            LabeledContent("在线率", value: ratio(up.ratio))
                            UptimeStrip(hours: up.hours, height: 22)
                        }
                    }
                }
                .monospacedDigit()
                if let top = host.top, !top.isEmpty {
                    Block("进程") {
                        ForEach(Array(top.enumerated()), id: \.offset) { _, process in
                            HStack {
                                Text(process.name)
                                Spacer(minLength: 8)
                                Text(bytes(process.mem)).foregroundStyle(.secondary)
                                Text(String(format: "%.1f%%", process.cpu)).frame(width: 58, alignment: .trailing)
                            }
                            .monospacedDigit().lineLimit(1)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .navigationTitle(host.name)
        }
    }
}
