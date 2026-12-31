#if DEBUG
import SwiftUI
import WidgetKit

/// 用真机尺寸预览各规格小组件：启动参数 -gallery，加 -offline 看掉线状态；-trend 看历史曲线。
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

    private func tile(_ family: WidgetFamily, _ w: CGFloat, _ h: CGFloat, padding: CGFloat = 16) -> some View {
        StatusWidgetView(entry: StatusEntry(date: .now, snapshot: snapshot), family: family) {
            Image(systemName: "arrow.clockwise")
        }
        .padding(padding).frame(width: w, height: h)
        .background(WidgetBackdrop()).clipShape(.rect(cornerRadius: 22))
    }
}

/// 只看额度卡片：启动参数 -quotas，加 -offline 用示例数据。
struct QuotaGallery: View {
    @State private var snapshot: Snapshot?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(snapshot?.quotaGroups(at: .now) ?? []) { QuotaCard(group: $0, bill: nil) }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
        }
        .task {
            snapshot = ProcessInfo.processInfo.arguments.contains("-offline") ? .sample() : try? await API.fetch()
        }
    }
}

/// 账本小组件预览：启动参数 -billsgallery。
struct BillsGallery: View {
    private let bills = Bills.sample()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 16) {
                    tile(.systemSmall, 158, 158)
                    tile(.accessoryRectangular, 160, 72, padding: 4)
                }
                tile(.systemMedium, 338, 158)
            }
            .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity)
        .background(Color(.systemGray4))
    }

    private func tile(_ family: WidgetFamily, _ w: CGFloat, _ h: CGFloat, padding: CGFloat = 16) -> some View {
        BillsWidgetView(entry: BillsEntry(date: .now, bills: bills), family: family)
            .padding(padding).frame(width: w, height: h)
            .background(WidgetBackdrop()).clipShape(.rect(cornerRadius: 22))
    }
}
#endif
