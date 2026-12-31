import SwiftUI
import WidgetKit

/// 每小时或每天一根柱子，一次画完。没有用量的时段只画底座。
struct UsageBars: View {
    let points: [Usage.Point]
    var selected: Int?

    var body: some View {
        Canvas { canvas, size in
            let most = max(points.map(\.cost).max() ?? 0, 0.01)
            let step = size.width / CGFloat(max(1, points.count))
            for (i, point) in points.enumerated() {
                let height = max(3, size.height * point.cost / most)
                let bar = Path(roundedRect: CGRect(x: CGFloat(i) * step + step * 0.12, y: size.height - height, width: step * 0.76, height: height), cornerRadius: min(3, step * 0.2))
                let color: Color = point.cost > 0 ? .blue : .primary.opacity(0.1)
                canvas.fill(bar, with: .color(selected == nil || selected == i ? color : color.opacity(0.35)))
            }
        }
        .widgetAccentable()
        .accessibilityHidden(true)
    }
}
