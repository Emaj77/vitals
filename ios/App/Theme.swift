import SwiftUI

extension Issue.Level? {
    var color: Color {
        switch self {
        case .none: Color(red: 0.16, green: 0.87, blue: 0.66)
        case .warn: Color(red: 1.0, green: 0.66, blue: 0.22)
        case .bad: Color(red: 1.0, green: 0.30, blue: 0.36)
        }
    }
}

/// CPU、内存、磁盘各有固定颜色，超过阈值才变橙变红。
enum Tone {
    static let cpu = Color(red: 0.20, green: 0.88, blue: 0.72)
    static let mem = Color(red: 0.28, green: 0.66, blue: 1.0)
    static let disk = Color(red: 0.62, green: 0.50, blue: 1.0)
    static let down = Color(red: 0.26, green: 0.80, blue: 0.95)
    static let up = Color(red: 0.93, green: 0.47, blue: 0.86)

    static func metric(_ name: String, _ value: Double) -> Color {
        let level = levelColor(value)
        if level != .primary { return level }
        return name == "CPU" ? cpu : name == "内存" ? mem : disk
    }
}

/// 页面底：顶部一片随状态变色的光，往下淡出。静态绘制，只在状态变化时过渡。
struct Aurora: View {
    @Environment(\.colorScheme) private var scheme
    let tint: Color
    let second: Color

    init(tint: Color, second: Color = Color(red: 0.25, green: 0.45, blue: 1.0)) {
        (self.tint, self.second) = (tint, second)
    }

    /// 橙、红和蓝混在一起发脏，换成同一侧的暖色。
    init(level: Issue.Level?) {
        self.init(tint: level.color, second: level == nil ? Color(red: 0.25, green: 0.45, blue: 1.0) : level == .warn ? Color(red: 0.80, green: 0.22, blue: 0.42) : Color(red: 0.55, green: 0.16, blue: 0.70))
    }

    var body: some View {
        let dark = scheme == .dark
        let base = dark ? Color(red: 0.027, green: 0.035, blue: 0.06) : Color(.systemGroupedBackground)
        ZStack(alignment: .top) {
            base
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.45], [0.62, 0.38], [1, 0.55],
                [0, 1], [0.5, 1], [1, 1],
            ], colors: [
                second.opacity(0.55), tint.opacity(0.45), second.opacity(0.25),
                tint.opacity(0.35), second.opacity(0.30), tint.opacity(0.28),
                base.opacity(0), base.opacity(0), base.opacity(0),
            ])
            .frame(height: 460)
            .opacity(dark ? 0.75 : 0.5)
        }
        .ignoresSafeArea()
        .animation(.smooth(duration: 1.2), value: tint)
    }
}

extension View {
    func card(padding: CGFloat = 18) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading).modifier(CardFace())
    }
}

/// 不用模糊材质，长列表滚动时不额外耗 GPU。
private struct CardFace: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        content
            .background(scheme == .dark ? AnyShapeStyle(Color(red: 0.10, green: 0.115, blue: 0.16).opacity(0.86)) : AnyShapeStyle(Color.white.opacity(0.88)), in: shape)
            .overlay { shape.strokeBorder(LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.16 : 0.9), .white.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1) }
            .contentShape(shape)
    }
}

/// 心电图：一条持续走动的光迹。不在屏幕上或开了「减弱动态效果」时停住。
struct Pulse: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase
    let color: Color
    var flat = false
    @State private var visible = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still || !visible || phase != .active)) { context in
            let still = still
            Canvas { canvas, size in
                let span = 3.2 // 光迹扫过整屏的秒数
                let head = still ? 1 : (context.date.timeIntervalSinceReferenceDate / span).truncatingRemainder(dividingBy: 1)
                let steps = 180
                func point(_ x: Double) -> CGPoint {
                    let height: Double = flat ? 0 : Self.wave(x * 3)
                    return CGPoint(x: x * size.width, y: size.height * (0.62 - 0.52 * height))
                }
                var path = Path()
                path.move(to: point(0))
                for i in 1...steps { path.addLine(to: point(Double(i) / Double(steps))) }
                // 整条一笔画完，用渐变表现离光头越远越淡
                var stops: [Double] = (0...24).map { Double($0) / 24 } + [head, min(1, head + 0.001)]
                stops.sort()
                func shade(_ strength: Double) -> GraphicsContext.Shading {
                    let colors = stops.map { x -> Gradient.Stop in
                        let age: Double = x <= head ? head - x : head - x + 1
                        let alpha: Double = still ? 0.8 : pow(1 - age, 1.8)
                        return Gradient.Stop(color: color.opacity(strength * alpha), location: x)
                    }
                    return .linearGradient(Gradient(stops: colors), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
                }
                canvas.stroke(path, with: shade(0.2), style: .init(lineWidth: 8, lineJoin: .round))
                canvas.stroke(path, with: shade(1), style: .init(lineWidth: 2.2, lineJoin: .round))
                if !still {
                    let tip = point(head)
                    canvas.fill(Path(ellipseIn: CGRect(x: tip.x - 9, y: tip.y - 9, width: 18, height: 18)), with: .color(color.opacity(0.25)))
                    canvas.fill(Path(ellipseIn: CGRect(x: tip.x - 3.5, y: tip.y - 3.5, width: 7, height: 7)), with: .color(.white))
                }
            }
        }
        .onScrollVisibilityChange(threshold: 0.05) { visible = $0 }
        .accessibilityHidden(true)
    }

    /// 一次心跳：P 波、QRS、T 波。
    private nonisolated static func wave(_ x: Double) -> Double {
        let t = x.truncatingRemainder(dividingBy: 1)
        func bump(_ center: Double, _ width: Double, _ height: Double) -> Double { height * exp(-pow((t - center) / width, 2)) }
        let beat = bump(0.415, 0.012, -0.18) + bump(0.45, 0.016, 1) + bump(0.487, 0.014, -0.34)
        return beat + bump(0.28, 0.035, 0.14) + bump(0.66, 0.05, 0.24)
    }
}

/// 三层圆环：外 CPU、中 内存、内 磁盘。
struct Rings: View {
    let host: Host
    let size: CGFloat
    var dim = false

    var body: some View {
        let line = size * 0.085
        let metrics = host.metrics
        ZStack {
            ForEach(metrics.indices, id: \.self) { i in
                ring(metrics[i], line: line).padding(line * (0.5 + 1.4 * CGFloat(i)))
            }
        }
        .frame(width: size, height: size)
        .saturation(dim ? 0 : 1).opacity(dim ? 0.4 : 1)
        .accessibilityHidden(true)
    }

    private func ring(_ metric: Metric, line: CGFloat) -> some View {
        let color = Tone.metric(metric.name, metric.value)
        let part = min(max(metric.value, 0.4), 100) / 100
        let fill = AngularGradient(colors: [color.opacity(0.55), color], center: .center, startAngle: .zero, endAngle: .degrees(360 * max(0.05, part)))
        return ZStack {
            Circle().stroke(color.opacity(0.16), lineWidth: line)
            Circle().trim(from: 0, to: part)
                .stroke(fill, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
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

/// 卡片里的小曲线，中间没数据就断开。
struct Sparkline: View {
    let values: [Double?]
    let color: Color

    var body: some View {
        Canvas { canvas, size in
            let known = values.compactMap(\.self)
            guard values.count > 1, let low = known.min(), let high = known.max() else { return }
            let span = max(high - low, 8)
            var path = Path(), open = false, last = CGPoint.zero
            for (i, value) in values.enumerated() {
                guard let value else { open = false; continue }
                last = CGPoint(x: size.width * CGFloat(i) / CGFloat(values.count - 1), y: 3 + (size.height - 6) * (1 - (value - low) / span))
                if open { path.addLine(to: last) } else { path.move(to: last) }
                open = true
            }
            canvas.stroke(path, with: .linearGradient(Gradient(colors: [color.opacity(0.25), color]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)),
                          style: .init(lineWidth: 2, lineCap: .round, lineJoin: .round))
            canvas.fill(Path(ellipseIn: CGRect(x: last.x - 2.5, y: last.y - 2.5, width: 5, height: 5)), with: .color(color))
        }
        .accessibilityHidden(true)
    }
}

/// 按住后左右滑动读数，不影响页面上下滚动。
struct Scrub: UIGestureRecognizerRepresentable {
    let onMove: (CGFloat?) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.12
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: onMove(context.converter.localLocation.x)
        case .ended, .cancelled, .failed: onMove(nil)
        default: break
        }
    }
}

/// 数字变化时滚动过渡。
struct Rolling: View {
    let text: String

    var body: some View {
        Text(text).monospacedDigit().contentTransition(.numericText()).animation(.snappy, value: text)
    }
}
