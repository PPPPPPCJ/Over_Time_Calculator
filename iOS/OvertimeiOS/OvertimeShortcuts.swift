import AppIntents
import Foundation
import OvertimeCore

extension Notification.Name {
    static let overtimeExternalStoreDidUpdate = Notification.Name("com.colinpeng.overtimebar.externalStoreDidUpdate")
}

private enum ShortcutOvertimeHelper {
    static func quickAddToday(minutes delta: Int) async -> String {
        let store = OvertimeStore()
        let syncCfg = SyncConfigStore().config
        let today = DateKeyHelper.dateKey(from: Date())

        var entry = store.entry(for: today) ?? DailyEntry(
            dateKey: today,
            rateType: DateKeyHelper.defaultRateType(forDateKey: today)
        )
        entry.overtimeMinutes = max(0, min(24 * 60, entry.overtimeMinutes + delta))
        store.upsertEntry(entry)

        let totalStr = OvertimeCalculator.formatHours(entry.overtimeMinutes)
        var syncSuffix = ""
        if syncCfg.enabled && syncCfg.isConfigured {
            if let _ = try? await GitHubSyncClient().sync(
                store: store,
                config: syncCfg,
                deviceLabel: "iPhone-Shortcut",
                preserveLocalDesktopLayout: false
            ) {
                syncSuffix = "，已同步至私有云"
            }
        }

        await MainActor.run {
            NotificationCenter.default.post(name: .overtimeExternalStoreDidUpdate, object: nil)
        }
        return "今日（\(today.dropFirst(5))）加班已累计 \(totalStr) 小时\(syncSuffix)"
    }

    static func toggleLiveTimer() async -> String {
        let store = OvertimeStore()
        let syncCfg = SyncConfigStore().config
        let now = Date()
        let msg: String

        if store.snapshot.activeTimer != nil {
            do {
                let saved = try store.stopAndCommitTimer(now: now)
                msg = "已结束计时，\(saved.dateKey.dropFirst(5)) 累计 \(OvertimeCalculator.formatHours(saved.overtimeMinutes)) 小时"
            } catch {
                return error.localizedDescription
            }
        } else {
            store.startTimer(now: now)
            msg = "已开始加班计时（始于 \(OvertimeCalculator.formatClockTime(from: now))）"
        }

        if syncCfg.enabled && syncCfg.isConfigured {
            _ = try? await GitHubSyncClient().sync(
                store: store,
                config: syncCfg,
                deviceLabel: "iPhone-Shortcut",
                preserveLocalDesktopLayout: false
            )
        }

        await MainActor.run {
            NotificationCenter.default.post(name: .overtimeExternalStoreDidUpdate, object: nil)
        }
        return msg
    }
}

struct QuickAddOneHourIntent: AppIntent {
    static let title: LocalizedStringResource = "今日加班 +1 小时"
    static let description = IntentDescription("快速将今日加班时长增加 1 小时，并自动同步到私有云与 Mac 小组件。")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = await ShortcutOvertimeHelper.quickAddToday(minutes: 60)
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

struct QuickAddTwoHoursIntent: AppIntent {
    static let title: LocalizedStringResource = "今日加班 +2 小时"
    static let description = IntentDescription("快速将今日加班时长增加 2 小时，并自动同步到私有云与 Mac 小组件。")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = await ShortcutOvertimeHelper.quickAddToday(minutes: 120)
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

struct ToggleOvertimeTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "开始或结束加班计时"
    static let description = IntentDescription("一键开启实时加班打卡，若已在计时则自动结束入账并同步。")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = await ShortcutOvertimeHelper.toggleLiveTimer()
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

struct OvertimeShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: QuickAddOneHourIntent(),
            phrases: [
                "用\(.applicationName)今日加班加一小时",
                "在\(.applicationName)记录一小时加班"
            ],
            shortTitle: "今日 +1h",
            systemImageName: "plus.circle.fill"
        )
        AppShortcut(
            intent: QuickAddTwoHoursIntent(),
            phrases: [
                "用\(.applicationName)今日加班加两小时",
                "在\(.applicationName)记录两小时加班"
            ],
            shortTitle: "今日 +2h",
            systemImageName: "clock.badge.checkmark.fill"
        )
        AppShortcut(
            intent: ToggleOvertimeTimerIntent(),
            phrases: [
                "用\(.applicationName)开始加班计时",
                "用\(.applicationName)切换加班打卡"
            ],
            shortTitle: "切换加班计时",
            systemImageName: "timer"
        )
    }
}
