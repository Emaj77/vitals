import BackgroundTasks
import SwiftUI
import UserNotifications
import WidgetKit

@main
struct VitalsApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-bills") {
                BillsView(preview: .sample())
            } else if ProcessInfo.processInfo.arguments.contains("-billsgallery") {
                BillsGallery()
            } else if ProcessInfo.processInfo.arguments.contains("-gallery") {
                Gallery()
            } else if ProcessInfo.processInfo.arguments.contains("-quotas") {
                QuotaGallery()
            } else if ProcessInfo.processInfo.arguments.contains("-trend") {
                NavigationStack { TrendView(title: "Mac mini", key: "host:macmini", names: [("cpu", "CPU"), ("mem", "内存"), ("disk", "磁盘")]) }
            } else {
                ContentView()
            }
            #else
            ContentView()
            #endif
        }
        .onChange(of: phase) { _, phase in
            guard phase == .background else { return }
            Alerts.schedule()
            // 小组件只在离开 App 后才看得到，前台刷新只会和 App 抢网络
            WidgetCenter.shared.reloadAllTimelines()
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

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        Task { if let ready = try? await API.register(token: token, kind: "alert") { Push.ready = ready } }
    }
}

enum Push {
    /// 后端能推送时，本地不再重复提醒。
    static var ready: Bool {
        get { UserDefaults.standard.bool(forKey: "push") }
        set { UserDefaults.standard.set(newValue, forKey: "push") }
    }

    @MainActor static func enable() async {
        guard (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true else { return }
        #if !targetEnvironment(simulator)
        UIApplication.shared.registerForRemoteNotifications()
        #endif
    }
}

enum Alerts {
    static let taskID = "\(Bundle.main.bundleIdentifier!).refresh"

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = .now.addingTimeInterval(15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// 后端没配推送时的后备：主机掉线、恢复各提醒一次。
    static func check(_ snapshot: Snapshot) async {
        for host in snapshot.hosts {
            let key = "offline.\(host.id)"
            let offline = !host.online(in: snapshot)
            guard offline != UserDefaults.standard.bool(forKey: key) else { continue }
            UserDefaults.standard.set(offline, forKey: key)
            if Push.ready { continue }
            let content = UNMutableNotificationContent()
            content.title = offline ? "\(host.name) 离线" : "\(host.name) 恢复在线"
            if offline { content.body = "最后上报 \(moment(host.at, from: snapshot.now))" }
            content.sound = .default
            try? await UNUserNotificationCenter.current().add(.init(identifier: key, content: content, trigger: nil))
        }
    }
}
