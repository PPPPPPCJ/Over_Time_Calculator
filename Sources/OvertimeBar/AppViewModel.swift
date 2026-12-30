import AppKit
import Foundation
import Observation
import OvertimeCore
import UniformTypeIdentifiers

enum PopoverTab: String, CaseIterable, Identifiable {
    case calendar = "日历"
    case stats = "统计"
    case batch = "批量"
    case settings = "设置"

    var id: String { rawValue }
}

struct DayActivityPoint: Sendable {
    let dateKey: String
    let shortLabel: String
    let minutes: Int
    let isToday: Bool
}

struct PendingCompOffShiftPrompt: Equatable, Sendable {
    let dateKey: String
    let targetTag: ShiftTag
    let manualCompOffMinutes: Int
}

@MainActor
@Observable
final class AppViewModel {
    static let shared = AppViewModel()

    private let store: OvertimeStore
    private let syncConfigStore: SyncConfigStore
    private let syncClient = GitHubSyncClient()
    let widgetController = DesktopWidgetController()

    var settings: AppSettings
    var entries: [String: DailyEntry]
    var cycleRateSnapshots: [String: CycleRateSnapshot]
    var activeTimer: ActiveTimer?

    var anchorYear: Int
    var anchorMonth: Int
    var currentDayKey: String
    var selectedDateKey: String
    var activeTab: PopoverTab = .calendar

    var now: Date = Date()
    var toastMessage: String?
    var toastIsError: Bool = false
    var pendingCompOffShiftPrompt: PendingCompOffShiftPrompt?
    var launchAtLoginEnabled: Bool = LaunchAtLoginManager.isEnabled

    var syncConfig: GitHubSyncConfig
    var isSyncing: Bool = false
    var lastSyncMessage: String?
    var lastSyncError: String?

    private var timerTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var autoSyncTask: Task<Void, Never>?
    private var periodicSyncTask: Task<Void, Never>?
    private var dayRolloverTask: Task<Void, Never>?
    private var openMainWindowAction: (() -> Void)?
    private var forceQuitAction: (() -> Void)?

    var isInstalledInApplications: Bool {
        LaunchAtLoginManager.isInstalledInApplications
    }

    func registerLifecycleHandlers(
        openMainWindow: @escaping () -> Void,
        forceQuit: @escaping () -> Void
    ) {
        self.openMainWindowAction = openMainWindow
        self.forceQuitAction = forceQuit
        ensureDesktopWidgetAttached()
    }

    func openMainWindow() {
        openMainWindowAction?()
    }

    func requestForceQuit() {
        if let forceQuitAction {
            forceQuitAction()
        } else {
            NSApplication.shared.terminate(nil)
        }
    }

    func refreshLaunchAtLoginStatus() {
        launchAtLoginEnabled = LaunchAtLoginManager.isEnabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLoginManager.setEnabled(enabled)
            launchAtLoginEnabled = LaunchAtLoginManager.isEnabled
            showToast(enabled ? "已开启开机自启（登录后自动显示桌面小组件）" : "已关闭开机自启")
        } catch {
            launchAtLoginEnabled = LaunchAtLoginManager.isEnabled
            showToast("设置开机自启失败：\(error.localizedDescription)", isError: true)
        }
    }

    func ensureDesktopWidgetAttached() {
        widgetController.attach(vm: self) { [weak self] in
            self?.openMainWindow()
        }
    }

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
        registerSystemDayChangeObservers()
        startDayRolloverLoop()
        startPeriodicSyncLoop()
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

    /// 桌面小组件与顶部菜单栏均固定聚焦「当前真实所在考勤周期/本月」的加班汇总，不受主窗口翻看历史月份影响
    var currentMonthDesktopSummary: CycleSummary {
        let today = DateKeyHelper.date(fromKey: currentDayKey) ?? Date()
        let anchor = DateKeyHelper.anchorYearMonth(for: today, cycleStartDay: settings.cycleStartDay)
        let activeCycle = DateKeyHelper.cycleRange(
            anchorYear: anchor.year,
            anchorMonth: anchor.month,
            cycleStartDay: settings.cycleStartDay
        )
        return OvertimeCalculator.summarize(
            entries: entries,
            cycle: activeCycle,
            settings: settings,
            cycleSnapshots: cycleRateSnapshots
        )
    }

    var lastSevenDaysActivity: [DayActivityPoint] {
        let cal = DateKeyHelper.gregorian
        let todayStr = currentDayKey
        let today = DateKeyHelper.date(fromKey: todayStr, calendar: cal) ?? Date()
        let weekdayShorts = ["", "日", "一", "二", "三", "四", "五", "六"]

        return (-6...0).compactMap { offset in
            guard let dt = cal.date(byAdding: .day, value: offset, to: today) else { return nil }
            let key = DateKeyHelper.dateKey(from: dt, calendar: cal)
            let wd = DateKeyHelper.weekday(for: dt, calendar: cal)
            let label = key == todayStr ? "今" : ((1...7).contains(wd) ? weekdayShorts[wd] : "")
            return DayActivityPoint(
                dateKey: key,
                shortLabel: label,
                minutes: entries[key]?.overtimeMinutes ?? 0,
                isToday: key == todayStr
            )
        }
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

    var menuBarText: String {
        if let timer = activeTimer {
            let elapsed = max(0, Int(now.timeIntervalSince(timer.startedAt)))
            let h = elapsed / 3600
            let m = (elapsed % 3600) / 60
            return String(format: "%02d:%02d", h, m)
        }
        guard settings.showHoursInMenuBar else { return "" }
        let totalMin = currentMonthDesktopSummary.totalOvertimeMinutes
        return totalMin > 0 ? "\(OvertimeCalculator.formatHours(totalMin))h" : "0h"
    }

    var elapsedTimerString: String {
        guard let timer = activeTimer else { return "00:00:00" }
        let sec = max(0, Int(now.timeIntervalSince(timer.startedAt)))
        let h = sec / 3600
        let m = (sec % 3600) / 60
        let s = sec % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    var storagePath: String {
        store.fileURL.path
    }

    // MARK: - Navigation

    func shiftCycle(by delta: Int) {
        let next = DateKeyHelper.shiftYearMonth(year: anchorYear, month: anchorMonth, delta: delta)
        anchorYear = next.year
        anchorMonth = next.month
        let cycle = currentCycle
        if selectedDateKey < cycle.startKey || selectedDateKey > cycle.endKey {
            if todayKey >= cycle.startKey && todayKey <= cycle.endKey {
                selectedDateKey = todayKey
            } else {
                selectedDateKey = cycle.startKey
            }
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
        widgetController.syncWithSettings()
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
        showToast(next.autoAdvanceAfterQuickSelect ? "已开启连录：点快捷工时后自动跳至下一天" : "已关闭连录模式")
    }

    func unlockCurrentCycleRate() {
        store.refreshCycleRateToCurrent(cycleKey: currentCycle.cycleKey)
        syncFromStore(triggerCloudSync: true)
        showToast("已按当前最新底薪与倍率重算 \(currentCycle.title)")
    }

    // MARK: - Quick Editing

    private func syncFromStore(triggerCloudSync: Bool = false) {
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
    }

    func toggleSelectedConvertToCompOff() {
        var entry = selectedEntry
        guard entry.overtimeMinutes > 0 else { return }
        entry.convertOvertimeToCompOff.toggle()
        store.upsertEntry(entry)
        syncFromStore(triggerCloudSync: true)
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
            if autoFilled > 0 {
                showToast("已记调休，自动扣减 \(OvertimeCalculator.formatHours(autoFilled))h（改回其他班次将自动撤销）")
            } else if cleared > 0 {
                showToast("已改回「\(tag.label)」，自动撤销 \(OvertimeCalculator.formatHours(cleared))h 调休扣减")
            }
        case let .needsManualCompOffConfirmation(targetTag, manualMinutes):
            pendingCompOffShiftPrompt = PendingCompOffShiftPrompt(
                dateKey: current.dateKey,
                targetTag: targetTag,
                manualCompOffMinutes: manualMinutes
            )
        }
    }

    func resolvePendingCompOffShiftPrompt(_ prompt: PendingCompOffShiftPrompt, keepManualCompOff: Bool) {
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
        showToast("已更新当日详情")
    }

    func clearSelectedDay() {
        store.deleteEntry(for: selectedDateKey)
        syncFromStore(triggerCloudSync: true)
        showToast("已清空 \(selectedDateKey) 记录")
    }

    // MARK: - Batch

    func applyBatch(
        dateKeys: [String],
        hours: Double,
        shiftTag: ShiftTag,
        overrideRateType: OvertimeRateType?,
        note: String
    ) {
        guard !dateKeys.isEmpty else {
            showToast("请先在日历中选择至少一天", isError: true)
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
        showToast("已批量更新 \(dateKeys.count) 天记录")
        activeTab = .calendar
    }

    func quickAddToday(minutes delta: Int) {
        refreshCurrentDayIfNeeded()
        let key = todayKey
        var entry = entries[key] ?? DailyEntry(
            dateKey: key,
            rateType: DateKeyHelper.defaultRateType(forDateKey: key)
        )
        entry.overtimeMinutes = max(0, min(24 * 60, entry.overtimeMinutes + delta))
        store.upsertEntry(entry)
        syncFromStore(triggerCloudSync: true)
        showToast("今日已累计 \(OvertimeCalculator.formatHours(entry.overtimeMinutes)) 小时")
    }

    func updateDesktopWidgetPreferences(
        visible: Bool? = nil,
        size: DesktopWidgetSize? = nil,
        alwaysOnTop: Bool? = nil,
        locked: Bool? = nil,
        opacity: Double? = nil
    ) {
        var next = settings
        if let visible { next.showDesktopWidget = visible }
        if let size { next.desktopWidgetSize = size }
        if let alwaysOnTop { next.desktopWidgetAlwaysOnTop = alwaysOnTop }
        if let locked { next.desktopWidgetLocked = locked }
        if let opacity { next.desktopWidgetOpacity = min(1.0, max(0.0, opacity)) }
        store.updateSettings(next, touchSyncTimestamp: false)
        syncFromStore(triggerCloudSync: false)
        widgetController.syncWithSettings()
    }

    func updateDesktopWidgetPosition(x: Double, y: Double) {
        var next = settings
        next.desktopWidgetX = x
        next.desktopWidgetY = y
        store.updateSettings(next, touchSyncTimestamp: false)
        self.settings = store.snapshot.settings
    }

    // MARK: - Settings

    func saveSettings(_ newSettings: AppSettings) {
        let oldStartDay = settings.cycleStartDay
        store.updateSettings(newSettings, touchSyncTimestamp: true)
        syncFromStore(triggerCloudSync: true)
        if oldStartDay != newSettings.cycleStartDay {
            let anchor = DateKeyHelper.anchorYearMonth(for: Date(), cycleStartDay: newSettings.cycleStartDay)
            anchorYear = anchor.year
            anchorMonth = anchor.month
        }
        widgetController.syncWithSettings()
        showToast("设置已生效")
    }

    // MARK: - Live Timer

    func startLiveTimer() {
        let nowDt = Date()
        refreshCurrentDayIfNeeded(now: nowDt)
        store.startTimer(now: nowDt)
        syncFromStore(triggerCloudSync: true)
        now = nowDt
        startTickerLoop()
        TimerNotificationHelper.scheduleReminders(startedAt: nowDt)
        showToast("已开始加班计时，菜单栏将实时显示")
    }

    func stopAndSaveLiveTimer() {
        do {
            let saved = try store.stopAndCommitTimer(now: Date())
            stopTickerLoop()
            TimerNotificationHelper.cancelReminders()
            syncFromStore(triggerCloudSync: true)
            selectedDateKey = saved.dateKey
            showToast("打卡完成，已累计 \(OvertimeCalculator.formatHours(saved.overtimeMinutes)) 小时")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func cancelLiveTimer() {
        store.cancelTimer()
        stopTickerLoop()
        TimerNotificationHelper.cancelReminders()
        syncFromStore(triggerCloudSync: true)
        showToast("已取消本次计时")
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

    // MARK: - Import / Export

    func exportCSV() {
        NSApplication.shared.activate()
        let panel = NSSavePanel()
        panel.title = "导出本周期加班账单（CSV）"
        panel.nameFieldStringValue = "安心记-\(currentCycle.anchorYear)-\(String(format: "%02d", currentCycle.anchorMonth)).csv"
        panel.allowedContentTypes = [.commaSeparatedText]

        guard panel.runModal() == .OK, let url = panel.url else { return }
        let csv = OvertimeCalculator.exportCSV(
            entries: entries,
            cycle: currentCycle,
            settings: settings,
            cycleSnapshots: cycleRateSnapshots
        )
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            showToast("CSV 导出成功")
        } catch {
            showToast("导出失败：\(error.localizedDescription)", isError: true)
        }
    }

    func exportBackupJSON() {
        NSApplication.shared.activate()
        let panel = NSSavePanel()
        panel.title = "导出全量 JSON 备份"
        panel.nameFieldStringValue = "安心记备份-\(todayKey).json"
        panel.allowedContentTypes = [.json]

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try store.exportBackupData()
            try data.write(to: url, options: [.atomic])
            showToast("JSON 备份已保存")
        } catch {
            showToast("备份失败：\(error.localizedDescription)", isError: true)
        }
    }

    func importBackupJSON() {
        NSApplication.shared.activate()
        let panel = NSOpenPanel()
        panel.title = "选择 JSON 备份文件（将与现有记录合并）"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let result = try store.importBackupData(data, merge: true)
            syncFromStore(triggerCloudSync: true)
            showToast("导入成功：新增 \(result.addedCount) 天，更新 \(result.updatedCount) 天")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func revealDataFolder() {
        NSWorkspace.shared.activateFileViewerSelecting([store.fileURL])
    }

    // MARK: - Private GitHub Cloud Sync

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
            showToast("云同步配置已保存")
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
                self.showToast("连接成功：\(repoName)（Private）")
            } catch {
                self.lastSyncError = error.localizedDescription
                self.showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func syncNow(silent: Bool = false) async {
        guard syncConfig.enabled, syncConfig.isConfigured else {
            if !silent {
                showToast("请先在「设置 → 云同步」填写私有仓库与 Token", isError: true)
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
                deviceLabel: "macOS",
                preserveLocalDesktopLayout: true
            )
            var updatedCfg = syncConfig
            updatedCfg.lastSyncedAt = outcome.syncedAt
            syncConfigStore.save(updatedCfg)
            syncConfig = updatedCfg
            lastSyncMessage = outcome.summaryMessage

            if outcome.pulledChanges {
                syncFromStore(triggerCloudSync: false)
                widgetController.syncWithSettings()
            }
            if !silent {
                showToast(outcome.summaryMessage)
            }
        } catch {
            lastSyncError = error.localizedDescription
            if !silent {
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func syncIfStale(minIntervalSeconds: TimeInterval = 30) {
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
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await self?.syncNow(silent: true)
        }
    }

    private func registerSystemDayChangeObservers() {
        let nc = NotificationCenter.default
        let dayNotifications: [Notification.Name] = [
            .NSCalendarDayChanged,
            .NSSystemClockDidChange,
            NSApplication.didBecomeActiveNotification
        ]
        for name in dayNotifications {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshCurrentDayIfNeeded()
                }
            }
        }

        let ws = NSWorkspace.shared.notificationCenter
        let wakeNotifications: [Notification.Name] = [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification
        ]
        for name in wakeNotifications {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshCurrentDayIfNeeded()
                    self?.syncIfStale(minIntervalSeconds: 30)
                }
            }
        }
    }

    private func startDayRolloverLoop() {
        dayRolloverTask?.cancel()
        dayRolloverTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { break }
                self?.refreshCurrentDayIfNeeded()
            }
        }
    }

    private func startPeriodicSyncLoop() {
        periodicSyncTask?.cancel()
        periodicSyncTask = Task { [weak self] in
            // 启动后延迟 3 秒拉一次远端最新记录，随后每 5 分钟自动后台同步一次
            try? await Task.sleep(for: .seconds(3))
            while !Task.isCancelled {
                if let self, self.syncConfig.enabled, self.syncConfig.autoSync, self.syncConfig.isConfigured {
                    await self.syncNow(silent: true)
                }
                try? await Task.sleep(for: .seconds(300))
            }
        }
    }

    // MARK: - Toast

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
}
