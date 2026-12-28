// 低电量和过热的提醒：菜单里的一行说明，加一条系统通知。
// 判断和动作都在后台服务里；没给通知权限或这个应用没在运行，保护照样生效。

import AppKit
import UserNotifications

final class SafeguardAlert: NSObject, UNUserNotificationCenterDelegate {
    private var last = Safeguard.none

    static func title(_ safeguard: Safeguard) -> String {
        switch safeguard {
        case .none: return ""
        case .hot: return L("机器温度偏高", "The Mac is running hot")
        case .batteryCutoff: return L("电量低，已停止防睡眠", "Battery low: no longer kept awake")
        case .heatCutoff: return L("机器过热，已停止防睡眠", "Too hot: no longer kept awake")
        }
    }

    static func detail(_ safeguard: Safeguard) -> String {
        let minutes = Int(HeatCutoff.standardGrace / 60)
        switch safeguard {
        case .none: return ""
        case .hot:
            return L("\(minutes) 分钟内不降温，就会停止防睡眠。请把它放到通风的地方。",
                     "If it stays hot for \(minutes) minutes, it will no longer be kept awake. Move it somewhere ventilated.")
        case .batteryCutoff:
            return L("电量降到了 \(BatteryCutoff.limit)%。接上电源或回到 \(BatteryCutoff.resume)% 后恢复。",
                     "The battery reached \(BatteryCutoff.limit)%. This resumes when you plug in or it is back at \(BatteryCutoff.resume)%.")
        case .heatCutoff:
            return L("凉下来并且开盖后恢复。", "This resumes once the Mac has cooled down and the lid is open.")
        }
    }

    func start() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            if !granted { NSLog("[safeguard] notifications not allowed: %@", error?.localizedDescription ?? "declined") }
        }
    }

    func update(_ safeguard: Safeguard) {
        guard safeguard != last else { return }
        last = safeguard
        guard safeguard != .none else { return }
        let content = UNMutableNotificationContent()
        content.title = Self.title(safeguard)
        content.body = Self.detail(safeguard)
        content.sound = .default
        // 固定标识：新的提醒替换旧的，不在通知中心里堆积。
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "safeguard", content: content, trigger: nil))
    }

    // 菜单栏应用在前台（比如开着体检窗口）时也要显示。
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
