import SwiftUI

extension Issue.Level? {
    var color: Color {
        switch self {
        case .none: .green
        case .warn: .orange
        case .bad: .red
        }
    }
}

/// CPU、内存、磁盘各有固定颜色，超过阈值才变橙变红。
enum Tone {
    static let cpu = Color.mint
    static let mem = Color.blue
    static let disk = Color.purple
    static let down = Color.cyan
    static let up = Color.pink

    static func metric(_ name: String, _ value: Double) -> Color {
        let level = levelColor(value)
        if level != .primary { return level }
        return name == "CPU" ? cpu : name == "内存" ? mem : disk
    }
}

/// 24 小时可用率，每小时一格。
struct UptimeStrip: View {
    let hours: [Double?]
    var height: CGFloat = 18

    var body: some View {
        Canvas { canvas, size in
            let step = size.width / CGFloat(max(1, hours.count))
            for (i, value) in hours.enumerated() {
                let color: Color = value.map { $0 >= 0.999 ? Issue.Level?.none.color : $0 >= 0.9 ? .orange : .red } ?? .gray.opacity(0.25)
                let rect = CGRect(x: CGFloat(i) * step + step * 0.16, y: 0, width: step * 0.68, height: size.height)
                canvas.fill(Path(roundedRect: rect, cornerRadius: step * 0.3), with: .color(color))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// 按住后左右滑动读数，回传横向位置 0–1；不影响列表上下滚动。
struct ScrubArea: UIViewRepresentable {
    let onMove: (Double?) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.move))
        press.minimumPressDuration = 0.12
        view.addGestureRecognizer(press)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.onMove = onMove }
    func makeCoordinator() -> Coordinator { Coordinator(onMove: onMove) }

    @MainActor final class Coordinator: NSObject {
        var onMove: (Double?) -> Void
        init(onMove: @escaping (Double?) -> Void) { self.onMove = onMove }

        @objc func move(_ press: UILongPressGestureRecognizer) {
            guard let view = press.view, view.bounds.width > 0 else { return }
            let active = press.state == .began || press.state == .changed
            onMove(active ? min(1, max(0, press.location(in: view).x / view.bounds.width)) : nil)
        }
    }
}

/// 标志右下角带状态点。描边用列表底色，不走离屏遮罩。
struct StatusLogo: View {
    let name: String
    let size: CGFloat
    let color: Color

    var body: some View {
        let dot = size * 0.32
        Logo(name: name, size: size).overlay(alignment: .bottomTrailing) {
            Circle().fill(color).stroke(Color(.secondarySystemGroupedBackground), lineWidth: dot * 0.22)
                .frame(width: dot, height: dot).offset(x: dot * 0.12, y: dot * 0.12)
        }
    }
}

/// 三个系统仪表：CPU、内存、磁盘。
struct HostGauges: View {
    let host: Host
    let online: Bool

    var body: some View {
        HStack {
            ForEach(host.metrics) { metric in
                VStack(spacing: 4) {
                    Gauge(value: min(metric.value, 100), in: 0...100) { EmptyView() } currentValueLabel: { Text(percent(metric.value)) }
                        .gaugeStyle(.accessoryCircularCapacity).tint(Tone.metric(metric.name, metric.value))
                    Text(metric.name).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
        .opacity(online ? 1 : 0.35)
    }
}
