import SwiftUI
import WidgetKit

/// 圆形品牌标志。锁屏和主屏着色模式会抹掉底色，那时只画单色图形。
struct Logo: View {
    @Environment(\.widgetRenderingMode) private var mode
    let name: String
    let size: CGFloat
    var mono = false
    /// 订阅名、模型名只要包含已有标志名就复用（如 "Claude Pro"）。
    var contains = false

    private struct Mark {
        var image: String
        var monoImage: String?
        var scale: CGFloat = 0.58
        var tint: Color?
        var disc: Color
    }

    private static let marks: [String: Mark] = [
        "Claude": Mark(image: "claude", scale: 0.6, disc: Color(red: 0.94, green: 0.93, blue: 0.90)),
        "ChatGPT": Mark(image: "openai", scale: 0.6, tint: Color(.systemBackground), disc: .primary),
        "OpenCode Go": Mark(image: "opencode", monoImage: "opencode-mono", scale: 0.6, disc: Color(.opencodeDisc)),
        "WorkBuddy": Mark(image: "workbuddy", monoImage: "workbuddy-mono", scale: 1, disc: .clear),
        "DeepSeek": Mark(image: "deepseek", monoImage: "deepseek-mono", scale: 0.66, disc: Color(red: 0.92, green: 0.94, blue: 1.0)),
        "Gemini": Mark(image: "gemini-mono", scale: 0.62, tint: Color(red: 0.19, green: 0.53, blue: 1.0), disc: Color(red: 0.93, green: 0.95, blue: 1.0)),
        "VPS": Mark(image: "ubuntu", scale: 0.66, tint: .white, disc: Color(red: 0.914, green: 0.329, blue: 0.125)),
    ]

    var body: some View {
        Group {
            if mono || mode != .fullColor { flat } else { full }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel(name)
    }

    private var resolvedName: String {
        if Self.marks[name] != nil || !contains { return name }
        let lower = name.lowercased()
        if lower.contains("gpt") || lower.contains("codex") { return "ChatGPT" }
        if lower.contains("opencode") { return "OpenCode Go" }
        return Self.marks.keys.first { lower.contains($0.lowercased()) } ?? name
    }

    @ViewBuilder private var full: some View {
        if let mark = Self.marks[resolvedName] {
            ZStack {
                Circle().fill(mark.disc)
                picture(mark.image, tint: mark.tint).frame(width: size * mark.scale, height: size * mark.scale)
            }
            .clipShape(.circle)
        } else {
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(white: 0.45), Color(white: 0.25)], startPoint: .top, endPoint: .bottom))
                symbol(0.5).foregroundStyle(.white)
            }
        }
    }

    @ViewBuilder private var flat: some View {
        if let mark = Self.marks[resolvedName] {
            picture(mark.monoImage ?? mark.image, tint: .primary).padding(size * 0.08)
        } else {
            symbol(0.68)
        }
    }

    @ViewBuilder private func picture(_ image: String, tint: Color?) -> some View {
        if let tint {
            Image(image).renderingMode(.template).resizable().scaledToFit().foregroundStyle(tint)
        } else {
            Image(image).resizable().scaledToFit()
        }
    }

    /// Mac mini 用苹果自带的设备图形；没收录标志的服务用首字母。
    @ViewBuilder private func symbol(_ scale: CGFloat) -> some View {
        if name == "Mac mini" {
            Image(systemName: "macmini.fill").font(.system(size: size * scale))
        } else {
            Text(name.prefix(1)).font(.system(size: size * scale, weight: .semibold, design: .rounded))
        }
    }
}

private extension UIColor {
    static let opencodeDisc = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.07, alpha: 1) : UIColor(white: 0.95, alpha: 1) }
}

/// 进度环围着标志。value 为空表示离线。
struct LogoRing: View {
    let name: String
    let value: Double?
    let size: CGFloat
    var color: Color?

    var body: some View {
        let width = size * 0.095
        ZStack {
            Circle().stroke(value == nil ? AnyShapeStyle(.red) : AnyShapeStyle(.primary.opacity(0.1)), lineWidth: width)
            if let value, value > 0 {
                Circle().trim(from: 0, to: min(value, 100) / 100)
                    .stroke((color ?? barColor(value)).gradient, style: .init(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .widgetAccentable()
            }
            Logo(name: name, size: size * 0.7).opacity(value == nil ? 0.4 : 1)
        }
        .padding(width / 2)
        .frame(width: size, height: size)
    }
}
