#if DEBUG
import SwiftUI
import WidgetKit

/// 用真机尺寸预览各规格小组件：启动参数 -gallery，加 -offline 看掉线状态。
struct Gallery: View {
    @State private var snapshot: Snapshot?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 16) {
                    tile(.systemSmall, 158, 158)
                    VStack(spacing: 12) {
                        tile(.accessoryRectangular, 160, 72, padding: 4)
                        tile(.accessoryCircular, 72, 72, padding: 4)
                    }
                }
                tile(.systemMedium, 338, 158)
                tile(.systemLarge, 338, 354)
                HStack(spacing: 16) {
                    framed(158, 158) { UsageWidgetView(usage: snapshot?.usage, family: .systemSmall) }
                    framed(158, 158) { BillsWidgetView(entry: BillsEntry(date: .now, bills: snapshot?.bills), family: .systemSmall) }
                }
                framed(338, 158) { UsageWidgetView(usage: snapshot?.usage, family: .systemMedium) }
            }
            .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity)
        .background(Color(.systemGray4))
        .task {
            snapshot = ProcessInfo.processInfo.arguments.contains("-offline")
                ? .sample(vpsOffline: true) : try? await API.fetch()
        }
    }

    private func framed(_ w: CGFloat, _ h: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        content().padding(16).frame(width: w, height: h).background(WidgetBackdrop()).clipShape(.rect(cornerRadius: 22))
    }

    private func tile(_ family: WidgetFamily, _ w: CGFloat, _ h: CGFloat, padding: CGFloat = 16) -> some View {
        StatusWidgetView(entry: StatusEntry(date: .now, snapshot: snapshot), family: family) {
            Image(systemName: "arrow.clockwise")
        }
        .padding(padding).frame(width: w, height: h)
        .background(WidgetBackdrop()).clipShape(.rect(cornerRadius: 22))
    }
}
#endif
