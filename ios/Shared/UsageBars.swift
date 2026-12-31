import SwiftUI
import WidgetKit

let usageGradient = LinearGradient(colors: [Color(red: 0.36, green: 0.86, blue: 1.0), Color(red: 0.45, green: 0.42, blue: 1.0)], startPoint: .top, endPoint: .bottom)

/// 每小时或每天一根柱子。还没到的时段只画底座。
struct UsageBars: View {
    let points: [Usage.Point]
    @Binding var selected: Int?

    var body: some View {
        let most = max(points.map(\.cost).max() ?? 0, 0.01)
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: max(1.5, geo.size.width / CGFloat(max(1, points.count)) * 0.24)) {
                ForEach(points.indices, id: \.self) { i in
                    UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 1.5, bottomTrailingRadius: 1.5, topTrailingRadius: 4)
                        .fill(points[i].cost > 0 ? AnyShapeStyle(usageGradient) : AnyShapeStyle(.primary.opacity(0.1)))
                        .widgetAccentable()
                        .frame(height: max(3, geo.size.height * points[i].cost / most))
                        .opacity(selected == nil || selected == i ? 1 : 0.35)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}
