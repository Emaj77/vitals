import ActivityKit
import Foundation

/// 额度恢复倒计时：锁屏和灵动岛。倒计时由系统走，不需要推送。
struct ResetAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {}

    let service: String
    let window: String
    let start: Date
    let reset: Date
}
