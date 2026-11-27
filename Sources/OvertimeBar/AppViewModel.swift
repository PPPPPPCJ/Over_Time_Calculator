import AppKit
import Foundation
import Observation
import OvertimeCore
import UniformTypeIdentifiers

enum PopoverTab: String, CaseIterable, Identifiable {
    case calendar = "日历"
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

@MainActor
@Observable
final class AppViewModel {
    static let shared = AppViewModel()

    private let store: OvertimeStore
    let widgetController = DesktopWidgetController()

    var settings: AppSettings
    var entries: [String: DailyEntry]
    var activeTimer: ActiveTimer?

    var anchorYear: Int
    var anchorMonth: Int
    var selectedDateKey: String
    var activeTab: PopoverTab = .calendar

    var now: Date = Date()
    var toastMessage: String?
    var toastIsError: Bool = false
    var launchAtLoginEnabled: Bool = LaunchAtLoginManager.isEnabled

    private var timerTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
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

    init(store: OvertimeStore = OvertimeStore()) {
        self.store = store
        self.settings = store.snapshot.settings
        self.entries = store.snapshot.entries
        self.activeTimer = store.snapshot.activeTimer

        let today = Date()
        let anchor = DateKeyHelper.anchorYearMonth(for: today, cycleStartDay: store.snapshot.settings.cycleStartDay)
        self.anchorYear = anchor.year
        self.anchorMonth = anchor.month
        self.selectedDateKey = DateKeyHelper.dateKey(from: today)

        if self.activeTimer != nil {
            startTickerLoop()
        }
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
        OvertimeCalculator.summarize(entries: entries, cycle: currentCycle, settings: settings)
    }

    /// 桌面小组件固定聚焦「当前真实所在考勤周期/本月」的加班汇总，不受主窗口翻看历史月份影响
    var currentMonthDesktopSummary: CycleSummary {
        let today = Date()
        let anchor = DateKeyHelper.anchorYearMonth(for: today, cycleStartDay: settings.cycleStartDay)
        let activeCycle = DateKeyHelper.cycleRange(
            anchorYear: anchor.year,
            anchorMonth: anchor.month,
            cycleStartDay: settings.cycleStartDay
        )
        return OvertimeCalculator.summarize(entries: entries, cycle: activeCycle, settings: settings)
    }

    var lastSevenDaysActivity: [DayActivityPoint] {
        let cal = DateKeyHelper.gregorian
        let today = Date()
        let todayStr = DateKeyHelper.dateKey(from: today, calendar: cal)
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
        DateKeyHelper.dateKey(from: Date())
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
        let totalMin = cycleSummary.totalOvertimeMinutes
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
        let anchor = DateKeyHelper.anchorYearMonth(for: today, cycleStartDay: settings.cycleStartDay)
        anchorYear = anchor.year
        anchorMonth = anchor.month
        selectedDateKey = DateKeyHelper.dateKey(from: today)
    }

    func selectDate(_ date: Date) {
        selectedDateKey = DateKeyHelper.dateKey(from: date)
    }

    // MARK: - Quick Editing

    private func syncFromStore() {
        self.settings = store.snapshot.settings
        self.entries = store.snapshot.entries
        self.activeTimer = store.snapshot.activeTimer
    }

    func setQuickHours(_ hours: Double) {
        var entry = selectedEntry
        entry.overtimeMinutes = max(0, Int((hours * 60.0).rounded()))
        entry.startTime = nil
        entry.endTime = nil
        entry.crossesMidnight = false
        entry.breakMinutes = 0
        store.upsertEntry(entry)
        syncFromStore()
        if entry.overtimeMinutes == 0 {
            showToast("已清零当天工时")
        } else {
            showToast("已记录 \(OvertimeCalculator.formatHours(entry.overtimeMinutes)) 小时")
        }
    }

    func adjustMinutes(by delta: Int) {
        var entry = selectedEntry
        entry.overtimeMinutes = max(0, min(24 * 60, entry.overtimeMinutes + delta))
        entry.startTime = nil
        entry.endTime = nil
        store.upsertEntry(entry)
        syncFromStore()
    }

    func setRateType(_ rateType: OvertimeRateType) {
        var entry = selectedEntry
        entry.rateType = rateType
        store.upsertEntry(entry)
        syncFromStore()
    }

    func setShiftTag(_ tag: ShiftTag) {
        var entry = selectedEntry
        entry.shiftTag = tag
        if tag == .compOffUsed && entry.compOffUsedMinutes == 0 {
            entry.compOffUsedMinutes = Int((settings.hoursPerWorkday * 60.0).rounded())
        } else if tag != .compOffUsed && entry.compOffUsedMinutes > 0 && entry.shiftTag != .compOffUsed {
            // 保持手动填过的调休扣减，不强行清空
        }
        store.upsertEntry(entry)
        syncFromStore()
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
            syncFromStore()
            let crossHint = result.crossesMidnight ? "（跨夜）" : ""
            showToast("已保存 \(OvertimeCalculator.formatHours(result.durationMinutes)) 小时\(crossHint)")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func updateExtras(compOffUsedHours: Double, allowance: Double, deduction: Double, note: String) {
        var entry = selectedEntry
        entry.compOffUsedMinutes = max(0, Int((compOffUsedHours * 60.0).rounded()))
        entry.allowance = max(0, allowance)
        entry.deduction = max(0, deduction)
        entry.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        store.upsertEntry(entry)
        syncFromStore()
        showToast("已更新当日详情")
    }

    func clearSelectedDay() {
        store.deleteEntry(for: selectedDateKey)
        syncFromStore()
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
        syncFromStore()
        showToast("已批量更新 \(dateKeys.count) 天记录")
        activeTab = .calendar
    }

    func quickAddToday(minutes delta: Int) {
        let key = todayKey
        var entry = entries[key] ?? DailyEntry(
            dateKey: key,
            rateType: DateKeyHelper.defaultRateType(forDateKey: key)
        )
        entry.overtimeMinutes = max(0, min(24 * 60, entry.overtimeMinutes + delta))
        store.upsertEntry(entry)
        syncFromStore()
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
        store.updateSettings(next)
        syncFromStore()
        widgetController.syncWithSettings()
    }

    func updateDesktopWidgetPosition(x: Double, y: Double) {
        var next = settings
        next.desktopWidgetX = x
        next.desktopWidgetY = y
        store.updateSettings(next)
        self.settings = store.snapshot.settings
    }

    // MARK: - Settings

    func saveSettings(_ newSettings: AppSettings) {
        let oldStartDay = settings.cycleStartDay
        store.updateSettings(newSettings)
        syncFromStore()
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
        store.startTimer(now: Date())
        syncFromStore()
        now = Date()
        startTickerLoop()
        showToast("已开始加班计时，菜单栏将实时显示")
    }

    func stopAndSaveLiveTimer() {
        do {
            let saved = try store.stopAndCommitTimer(now: Date())
            stopTickerLoop()
            syncFromStore()
            selectedDateKey = saved.dateKey
            showToast("打卡完成，已累计 \(OvertimeCalculator.formatHours(saved.overtimeMinutes)) 小时")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func cancelLiveTimer() {
        store.cancelTimer()
        stopTickerLoop()
        syncFromStore()
        showToast("已取消本次计时")
    }

    private func startTickerLoop() {
        stopTickerLoop()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.activeTimer != nil else { break }
                self.now = Date()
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
        let csv = OvertimeCalculator.exportCSV(entries: entries, cycle: currentCycle, settings: settings)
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
            syncFromStore()
            showToast("导入成功：新增 \(result.addedCount) 天，更新 \(result.updatedCount) 天")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func revealDataFolder() {
        NSWorkspace.shared.activateFileViewerSelecting([store.fileURL])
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
