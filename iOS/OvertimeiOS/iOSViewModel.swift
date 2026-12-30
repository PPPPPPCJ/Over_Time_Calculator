import Foundation
import Observation
import OvertimeCore
import UIKit
import UserNotifications

enum iOSTab: Hashable {
    case calendar
    case stats
    case batch
    case settings
}

struct iOSPendingCompOffShiftPrompt: Equatable, Sendable {
    let dateKey: String
    let targetTag: ShiftTag
    let manualCompOffMinutes: Int
}

@MainActor
@Observable
final class iOSViewModel {
    private var store: OvertimeStore
    private let syncConfigStore: SyncConfigStore
    private let syncClient = GitHubSyncClient()

    var settings: AppSettings
    var entries: [String: DailyEntry]
    var cycleRateSnapshots: [String: CycleRateSnapshot]
    var activeTimer: ActiveTimer?

    var anchorYear: Int
    var anchorMonth: Int
    var currentDayKey: String
    var selectedDateKey: String
    var selectedTab: iOSTab = .calendar

    var now: Date = Date()
    var toastMessage: String?
    var toastIsError: Bool = false
    var pendingCompOffShiftPrompt: iOSPendingCompOffShiftPrompt?

    var syncConfig: GitHubSyncConfig
    var isSyncing: Bool = false
    var lastSyncMessage: String?
    var lastSyncError: String?

    private var timerTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var autoSyncTask: Task<Void, Never>?

    init(store: OvertimeStore = OvertimeStore(), syncConfigStore: SyncConfigStore = SyncConfigStore()) {
        self.store = store
        self.syncConfigStore = syncConfigStore
        self.settings = store.snapshot.settings
        self.entries = store.snapshot.entries
        self.cycleRateSnapshots = store.snapshot.cycleRateSnapshots
        self.activeTimer = store.snapshot.activeTimer
        self.syncConfig = syncConfigStore.config

        let today = Date()
        let todayStr = DateKeyHelper.dateKey(from: today)
        let anchor = DateKeyHelper.anchorYearMonth(for: today, cycleStartDay: store.snapshot.settings.cycleStartDay)
        self.anchorYear = anchor.year
        self.anchorMonth = anchor.month
        self.currentDayKey = todayStr
        self.selectedDateKey = todayStr

        if self.activeTimer != nil {
            startTickerLoop()
        }

        let nc = NotificationCenter.default
        nc.addObserver(
            forName: .overtimeExternalStoreDidUpdate,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reloadStoreFromDisk()
            }
        }
        for name in [Notification.Name.NSCalendarDayChanged, UIApplication.significantTimeChangeNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshCurrentDayIfNeeded()
                }
            }
        }
    }

    func reloadStoreFromDisk() {
        self.store = OvertimeStore(fileURL: store.fileURL)
        syncFromStore(triggerCloudSync: false)
    }

    var currentCycle: PayCycleRange {
        DateKeyHelper.cycleRange(
            anchorYear: anchorYear,
            anchorMonth: anchorMonth,
            cycleStartDay: settings.cycleStartDay
        )
    }

    var gridDays: [Date?] {
        DateKeyHelper.calendarGridDays(for: currentCycle)
    }

    var cycleSummary: CycleSummary {
        OvertimeCalculator.summarize(
            entries: entries,
            cycle: currentCycle,
            settings: settings,
            cycleSnapshots: cycleRateSnapshots
        )
    }

    var effectiveCycleSettings: AppSettings {
        OvertimeCalculator.effectiveSettings(
            for: currentCycle,
            globalSettings: settings,
            cycleSnapshots: cycleRateSnapshots
        ).settings
    }

    var isCurrentCycleRateLocked: Bool {
        cycleRateSnapshots[currentCycle.cycleKey] != nil
    }

    var recentTrends: [CycleTrendPoint] {
        OvertimeCalculator.recentCyclesTrend(
            entries: entries,
            anchorYear: anchorYear,
            anchorMonth: anchorMonth,
            count: 6,
            settings: settings,
            cycleSnapshots: cycleRateSnapshots
        )
    }

    var currentYearSummary: YearSummary {
        OvertimeCalculator.summarizeYear(
            entries: entries,
            year: anchorYear,
            settings: settings,
            cycleSnapshots: cycleRateSnapshots
        )
    }

    var currentCycleRecordedEntries: [DailyEntry] {
        OvertimeCalculator.recordedEntries(in: currentCycle, entries: entries)
    }

    var todayKey: String {
        currentDayKey
    }

    var selectedEntry: DailyEntry {
        if let existing = entries[selectedDateKey] {
            return existing
        }
        return DailyEntry(
            dateKey: selectedDateKey,
            rateType: DateKeyHelper.defaultRateType(forDateKey: selectedDateKey)
        )
    }

    var elapsedTimerString: String {
        guard let timer = activeTimer else { return "00:00:00" }
        let sec = max(0, Int(now.timeIntervalSince(timer.startedAt)))
        let h = sec / 3600
        let m = (sec % 3600) / 60
        let s = sec % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    // MARK: - Navigation

    func shiftCycle(by delta: Int) {
        let next = DateKeyHelper.shiftYearMonth(year: anchorYear, month: anchorMonth, delta: delta)
        anchorYear = next.year
        anchorMonth = next.month
        let cycle = currentCycle
        if selectedDateKey < cycle.startKey || selectedDateKey > cycle.endKey {
            selectedDateKey = (todayKey >= cycle.startKey && todayKey <= cycle.endKey) ? todayKey : cycle.startKey
        }
    }

    func jumpToToday() {
        let today = Date()
        refreshCurrentDayIfNeeded(now: today)
        let anchor = DateKeyHelper.anchorYearMonth(for: today, cycleStartDay: settings.cycleStartDay)
        anchorYear = anchor.year
        anchorMonth = anchor.month
        selectedDateKey = currentDayKey
    }

    func refreshCurrentDayIfNeeded(now currentNow: Date = Date()) {
        let latestKey = DateKeyHelper.dateKey(from: currentNow)
        guard latestKey != currentDayKey else { return }
        let previousDayKey = currentDayKey
        currentDayKey = latestKey
        self.now = currentNow
        if selectedDateKey == previousDayKey {
            selectedDateKey = latestKey
            let anchor = DateKeyHelper.anchorYearMonth(for: currentNow, cycleStartDay: settings.cycleStartDay)
            anchorYear = anchor.year
            anchorMonth = anchor.month
        }
    }

    func selectDate(_ date: Date) {
        selectedDateKey = DateKeyHelper.dateKey(from: date)
    }

    func jumpToCycle(year: Int, month: Int) {
        anchorYear = year
        anchorMonth = month
        let cycle = currentCycle
        if selectedDateKey < cycle.startKey || selectedDateKey > cycle.endKey {
            selectedDateKey = (todayKey >= cycle.startKey && todayKey <= cycle.endKey) ? todayKey : cycle.startKey
        }
    }

    func moveSelectedDate(byDays delta: Int) {
        guard let nextKey = DateKeyHelper.shiftDateKey(selectedDateKey, byDays: delta),
              let nextDate = DateKeyHelper.date(fromKey: nextKey)
        else { return }
        selectedDateKey = nextKey
        let cycle = currentCycle
        if nextKey < cycle.startKey || nextKey > cycle.endKey {
            let anchor = DateKeyHelper.anchorYearMonth(for: nextDate, cycleStartDay: settings.cycleStartDay)
            anchorYear = anchor.year
            anchorMonth = anchor.month
        }
    }

    func toggleAutoAdvance() {
        var next = settings
        next.autoAdvanceAfterQuickSelect.toggle()
        store.updateSettings(next, touchSyncTimestamp: false)
        syncFromStore(triggerCloudSync: false)
        hapticLight()
        showToast(next.autoAdvanceAfterQuickSelect ? "已开启连录：点工时自动跳至下一天" : "已关闭连录模式")
    }

    func unlockCurrentCycleRate() {
        store.refreshCycleRateToCurrent(cycleKey: currentCycle.cycleKey)
        syncFromStore(triggerCloudSync: true)
        hapticSuccess()
        showToast("已按最新薪资倍率重算 \(currentCycle.title)")
    }

    // MARK: - Editing

    private func syncFromStore(triggerCloudSync: Bool) {
        self.settings = store.snapshot.settings
        self.entries = store.snapshot.entries
        self.cycleRateSnapshots = store.snapshot.cycleRateSnapshots
        self.activeTimer = store.snapshot.activeTimer
        if self.activeTimer != nil && timerTask == nil {
            startTickerLoop()
        } else if self.activeTimer == nil && timerTask != nil {
            stopTickerLoop()
        }
        if triggerCloudSync {
            scheduleAutoSync()
        }
    }

    func setQuickHours(_ hours: Double) {
        let recordedDay = selectedDateKey.dropFirst(5)
        var entry = selectedEntry
        entry.overtimeMinutes = max(0, Int((hours * 60.0).rounded()))
        if entry.overtimeMinutes == 0 {
            entry.convertOvertimeToCompOff = false
        }
        entry.startTime = nil
        entry.endTime = nil
        entry.crossesMidnight = false
        entry.breakMinutes = 0
        store.upsertEntry(entry)
        syncFromStore(triggerCloudSync: true)
        hapticLight()
        if entry.overtimeMinutes == 0 {
            showToast("已清零 \(recordedDay) 工时")
        } else if settings.autoAdvanceAfterQuickSelect {
            moveSelectedDate(byDays: 1)
            showToast("\(recordedDay) 已记 \(OvertimeCalculator.formatHours(entry.overtimeMinutes))h → 跳至 \(selectedDateKey.dropFirst(5))")
        } else {
            showToast("已记录 \(OvertimeCalculator.formatHours(entry.overtimeMinutes)) 小时")
        }
    }

    func adjustMinutes(by delta: Int) {
        var entry = selectedEntry
        entry.overtimeMinutes = max(0, min(24 * 60, entry.overtimeMinutes + delta))
        if entry.overtimeMinutes == 0 {
            entry.convertOvertimeToCompOff = false
        }
        entry.startTime = nil
        entry.endTime = nil
        store.upsertEntry(entry)
        syncFromStore(triggerCloudSync: true)
        hapticLight()
    }

    func toggleSelectedConvertToCompOff() {
        var entry = selectedEntry
        guard entry.overtimeMinutes > 0 else { return }
        entry.convertOvertimeToCompOff.toggle()
        store.upsertEntry(entry)
        syncFromStore(triggerCloudSync: true)
        hapticLight()
        if entry.convertOvertimeToCompOff {
            showToast("当天加班已转为调休（不算加班费，不占月度计薪上限）")
        } else {
            showToast("已恢复当天加班计薪")
        }
    }

    func setRateType(_ rateType: OvertimeRateType) {
        var entry = selectedEntry
        entry.rateType = rateType
        store.upsertEntry(entry)
        syncFromStore(triggerCloudSync: true)
    }

    func setShiftTag(_ tag: ShiftTag) {
        let current = selectedEntry
        let defaultCompOffMinutes = Int((effectiveCycleSettings.hoursPerWorkday * 60.0).rounded())
        switch current.transitioningShiftTag(to: tag, defaultCompOffMinutes: defaultCompOffMinutes) {
        case let .applied(updated, autoFilled, cleared):
            guard updated != current else { return }
            store.upsertEntry(updated)
            syncFromStore(triggerCloudSync: true)
            hapticLight()
            if autoFilled > 0 {
                showToast("已记调休，自动扣减 \(OvertimeCalculator.formatHours(autoFilled))h（改回其他班次将自动撤销）")
            } else if cleared > 0 {
                showToast("已改回「\(tag.label)」，自动撤销 \(OvertimeCalculator.formatHours(cleared))h 调休扣减")
            }
        case let .needsManualCompOffConfirmation(targetTag, manualMinutes):
            hapticLight()
            pendingCompOffShiftPrompt = iOSPendingCompOffShiftPrompt(
                dateKey: current.dateKey,
                targetTag: targetTag,
                manualCompOffMinutes: manualMinutes
            )
        }
    }

    func resolvePendingCompOffShiftPrompt(_ prompt: iOSPendingCompOffShiftPrompt, keepManualCompOff: Bool) {
        pendingCompOffShiftPrompt = nil
        let existing = entries[prompt.dateKey] ?? DailyEntry(
            dateKey: prompt.dateKey,
            rateType: DateKeyHelper.defaultRateType(forDateKey: prompt.dateKey)
        )
        let updated = existing.resolvingManualCompOffShiftChange(
            to: prompt.targetTag,
            keepManualCompOff: keepManualCompOff
        )
        store.upsertEntry(updated)
        syncFromStore(triggerCloudSync: true)
        hapticSuccess()
        let hoursStr = OvertimeCalculator.formatHours(prompt.manualCompOffMinutes)
        if keepManualCompOff {
            showToast("已改为「\(prompt.targetTag.label)」，保留 \(hoursStr)h 调休扣减")
        } else {
            showToast("已改为「\(prompt.targetTag.label)」，并清空 \(hoursStr)h 调休扣减")
        }
    }

    func cancelPendingCompOffShiftPrompt() {
        pendingCompOffShiftPrompt = nil
    }

    func applyTimeRange(start: String, end: String, breakMinutes: Int) {
        do {
            let result = try OvertimeCalculator.calculateTimeRange(
                startTime: start,
                endTime: end,
                breakMinutes: breakMinutes
            )
            var entry = selectedEntry
            entry.overtimeMinutes = result.durationMinutes
            entry.startTime = start
            entry.endTime = end
            entry.crossesMidnight = result.crossesMidnight
            entry.breakMinutes = breakMinutes
            store.upsertEntry(entry)
            syncFromStore(triggerCloudSync: true)
            hapticSuccess()
            let crossHint = result.crossesMidnight ? "（跨夜）" : ""
            showToast("已保存 \(OvertimeCalculator.formatHours(result.durationMinutes)) 小时\(crossHint)")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func updateExtras(compOffUsedHours: Double, allowance: Double, deduction: Double, note: String) {
        let newCompOffMinutes = max(0, Int((compOffUsedHours * 60.0).rounded()))
        let updated = selectedEntry.updatingExtras(
            compOffUsedMinutes: newCompOffMinutes,
            allowance: allowance,
            deduction: deduction,
            note: note
        )
        store.upsertEntry(updated)
        syncFromStore(triggerCloudSync: true)
        hapticSuccess()
        showToast("已更新当日详情")
    }

    func clearSelectedDay() {
        store.deleteEntry(for: selectedDateKey)
        syncFromStore(triggerCloudSync: true)
        hapticLight()
        showToast("已清空 \(selectedDateKey) 记录")
    }

    func applyBatch(
        dateKeys: [String],
        hours: Double,
        shiftTag: ShiftTag,
        overrideRateType: OvertimeRateType?,
        note: String
    ) {
        guard !dateKeys.isEmpty else {
            showToast("请先选择至少一天", isError: true)
            return
        }
        let minutes = max(0, Int((hours * 60.0).rounded()))
        store.batchApply(
            dateKeys: dateKeys,
            overtimeMinutes: minutes,
            shiftTag: shiftTag,
            overrideRateType: overrideRateType,
            note: note
        )
        syncFromStore(triggerCloudSync: true)
        hapticSuccess()
        showToast("已批量更新 \(dateKeys.count) 天记录")
        selectedTab = .calendar
    }

    func saveSettings(_ newSettings: AppSettings) {
        let oldStartDay = settings.cycleStartDay
        store.updateSettings(newSettings, touchSyncTimestamp: true)
        syncFromStore(triggerCloudSync: true)
        if oldStartDay != newSettings.cycleStartDay {
            let anchor = DateKeyHelper.anchorYearMonth(for: Date(), cycleStartDay: newSettings.cycleStartDay)
            anchorYear = anchor.year
            anchorMonth = anchor.month
        }
        hapticSuccess()
        showToast("设置已保存并同步")
    }

    // MARK: - Live Timer

    func startLiveTimer() {
        let nowDt = Date()
        refreshCurrentDayIfNeeded(now: nowDt)
        store.startTimer(now: nowDt)
        syncFromStore(triggerCloudSync: true)
        now = nowDt
        startTickerLoop()
        scheduleTimerReminders(startedAt: nowDt)
        hapticSuccess()
        showToast("已开始加班计时，将同步至 Mac")
    }

    func stopAndSaveLiveTimer() {
        do {
            let saved = try store.stopAndCommitTimer(now: Date())
            stopTickerLoop()
            cancelTimerReminders()
            syncFromStore(triggerCloudSync: true)
            selectedDateKey = saved.dateKey
            hapticSuccess()
            showToast("打卡完成，已累计 \(OvertimeCalculator.formatHours(saved.overtimeMinutes)) 小时")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func cancelLiveTimer() {
        store.cancelTimer()
        stopTickerLoop()
        cancelTimerReminders()
        syncFromStore(triggerCloudSync: true)
        showToast("已取消本次计时")
    }

    private func scheduleTimerReminders(startedAt: Date) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let center = UNUserNotificationCenter.current()
            let ids = ["com.colinpeng.overtimebar.ios.3h", "com.colinpeng.overtimebar.ios.8h"]
            center.removePendingNotificationRequests(withIdentifiers: ids)
            let startStr = OvertimeCalculator.formatClockTime(from: startedAt)
            for (id, hours) in [(ids[0], 3), (ids[1], 8)] {
                let content = UNMutableNotificationContent()
                content.title = "加班计时已满 \(hours) 小时"
                content.body = "始于 \(startStr)，若已下班别忘了打开安心记结束保存。"
                content.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(hours * 3600), repeats: false)
                center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
        }
    }

    private func cancelTimerReminders() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: ["com.colinpeng.overtimebar.ios.3h", "com.colinpeng.overtimebar.ios.8h"]
        )
    }

    private func startTickerLoop() {
        stopTickerLoop()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.activeTimer != nil else { break }
                self.now = Date()
                self.refreshCurrentDayIfNeeded(now: self.now)
            }
        }
    }

    private func stopTickerLoop() {
        timerTask?.cancel()
        timerTask = nil
    }

    // MARK: - Cloud Sync & QR Pairing

    func applyPairingPayload(_ raw: String) -> Bool {
        guard let parsed = GitHubSyncConfig.fromPairingURL(raw) else {
            showToast("无效的配对二维码或链接", isError: true)
            return false
        }
        saveSyncConfig(parsed, syncImmediately: true)
        hapticSuccess()
        return true
    }

    func saveSyncConfig(_ next: GitHubSyncConfig, syncImmediately: Bool = false) {
        let cleaned = GitHubSyncConfig(
            enabled: next.enabled,
            owner: next.owner,
            repo: next.repo,
            branch: next.branch,
            filePath: next.filePath,
            token: next.token,
            autoSync: next.autoSync,
            lastSyncedAt: syncConfig.lastSyncedAt
        )
        syncConfigStore.save(cleaned)
        syncConfig = syncConfigStore.config
        lastSyncError = nil

        if syncImmediately && cleaned.enabled && cleaned.isConfigured {
            Task { [weak self] in
                await self?.syncNow(silent: false)
            }
        } else {
            showToast("同步配置已保存")
        }
    }

    func testSyncConnection(config overrideConfig: GitHubSyncConfig? = nil) {
        let target = overrideConfig ?? syncConfig
        guard !isSyncing else { return }
        isSyncing = true
        lastSyncError = nil
        Task { [weak self] in
            guard let self else { return }
            defer { self.isSyncing = false }
            do {
                let repoName = try await self.syncClient.verifyPrivateRepository(config: target)
                self.lastSyncMessage = "已连接私有仓库：\(repoName)"
                self.hapticSuccess()
                self.showToast("连接成功：\(repoName)")
            } catch {
                self.lastSyncError = error.localizedDescription
                self.showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func syncNow(silent: Bool = false) async {
        guard syncConfig.enabled, syncConfig.isConfigured else {
            if !silent {
                showToast("请先在「设置」中扫码配对或填写同步配置", isError: true)
            }
            return
        }
        guard !isSyncing else { return }
        isSyncing = true
        lastSyncError = nil
        defer { isSyncing = false }

        do {
            let outcome = try await syncClient.sync(
                store: store,
                config: syncConfig,
                deviceLabel: "iPhone",
                preserveLocalDesktopLayout: false
            )
            var updatedCfg = syncConfig
            updatedCfg.lastSyncedAt = outcome.syncedAt
            syncConfigStore.save(updatedCfg)
            syncConfig = updatedCfg
            lastSyncMessage = outcome.summaryMessage

            if outcome.pulledChanges {
                syncFromStore(triggerCloudSync: false)
            }
            if !silent {
                hapticSuccess()
                showToast(outcome.summaryMessage)
            }
        } catch {
            lastSyncError = error.localizedDescription
            if !silent {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func syncIfStale(minIntervalSeconds: TimeInterval = 15) {
        guard syncConfig.enabled, syncConfig.autoSync, syncConfig.isConfigured, !isSyncing else { return }
        if let last = syncConfig.lastSyncedAt, Date().timeIntervalSince(last) < minIntervalSeconds {
            return
        }
        Task { [weak self] in
            await self?.syncNow(silent: true)
        }
    }

    private func scheduleAutoSync() {
        guard syncConfig.enabled, syncConfig.autoSync, syncConfig.isConfigured else { return }
        autoSyncTask?.cancel()
        autoSyncTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            await self?.syncNow(silent: true)
        }
    }

    // MARK: - Export Helpers (for iOS ShareLink)

    func makeCSVExportURL() -> URL? {
        let csv = OvertimeCalculator.exportCSV(
            entries: entries,
            cycle: currentCycle,
            settings: settings,
            cycleSnapshots: cycleRateSnapshots
        )
        let name = "安心记-\(currentCycle.anchorYear)-\(String(format: "%02d", currentCycle.anchorMonth)).csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    func makeJSONBackupURL() -> URL? {
        let name = "安心记备份-\(todayKey).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            let data = try store.exportBackupData()
            try data.write(to: url, options: [.atomic])
            return url
        } catch {
            return nil
        }
    }

    // MARK: - Toast & Haptics

    func showToast(_ message: String, isError: Bool = false) {
        toastTask?.cancel()
        toastMessage = message
        toastIsError = isError
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }

    private func hapticLight() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func hapticSuccess() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
