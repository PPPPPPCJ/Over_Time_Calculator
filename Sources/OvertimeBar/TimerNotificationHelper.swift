import Foundation
import OvertimeCore
import UserNotifications

enum TimerNotificationHelper {
    private static let reminder3hID = "com.personal.overtimebar.timer.3h"
    private static let reminder8hID = "com.personal.overtimebar.timer.8h"

    static func scheduleReminders(startedAt: Date) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [reminder3hID, reminder8hID])

            let clockStr = OvertimeCalculator.formatClockTime(from: startedAt)
            enqueue(
                center: center,
                id: reminder3hID,
                afterSeconds: 3 * 3600,
                title: "加班计时已满 3 小时",
                body: "本次打卡始于 \(clockStr)。如已下班，记得点击菜单栏结束并保存工时。"
            )
            enqueue(
                center: center,
                id: reminder8hID,
                afterSeconds: 8 * 3600,
                title: "加班计时仍在运行（已满 8 小时）",
                body: "本次打卡始于 \(clockStr)，请确认是否忘记结束计时（超过 24 小时需手动拆分）。"
            )
        }
    }

    static func cancelReminders() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [reminder3hID, reminder8hID]
        )
    }

    private static func enqueue(
        center: UNUserNotificationCenter,
        id: String,
        afterSeconds: TimeInterval,
        title: String,
        body: String
    ) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: afterSeconds, repeats: false)
        let req = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        center.add(req)
    }
}
