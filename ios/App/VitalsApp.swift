import BackgroundTasks
import SwiftUI
import UserNotifications
import WidgetKit

@main
struct VitalsApp: App {
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-gallery") { Gallery() } else { ContentView() }
            #else
            ContentView()
            #endif
        }
        .onChange(of: phase) { _, phase in
            if phase == .background { Alerts.schedule() }
        }
        .backgroundTask(.appRefresh(Alerts.taskID)) {
            Alerts.schedule()
            if let snapshot = try? await API.fetch() {
                await Alerts.check(snapshot)
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }
}

enum Alerts {
    static let taskID = "\(Bundle.main.bundleIdentifier!).refresh"

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = .now.addingTimeInterval(15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// 主机掉线、恢复各提醒一次。
    static func check(_ snapshot: Snapshot) async {
        for host in snapshot.hosts {
            let key = "offline.\(host.id)"
            let offline = !host.online(in: snapshot)
            guard offline != UserDefaults.standard.bool(forKey: key) else { continue }
            UserDefaults.standard.set(offline, forKey: key)
            let content = UNMutableNotificationContent()
            content.title = offline ? "\(host.name) 离线" : "\(host.name) 恢复在线"
            if offline { content.body = "最后上报 \(moment(host.at, from: snapshot.now))" }
            content.sound = .default
            try? await UNUserNotificationCenter.current().add(.init(identifier: key, content: content, trigger: nil))
        }
    }
}
