import Foundation
import OvertimeCore

var passed = 0
var failed = 0

@MainActor
func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if condition() {
        passed += 1
        print("  ✔ \(message)")
    } else {
        failed += 1
        print("  ✘ FAILED: \(message)")
    }
}

@MainActor
func expectApprox(_ a: Double, _ b: Double, tol: Double = 0.01, _ message: String) {
    expect(abs(a - b) <= tol, "\(message) (got \(a), expected \(b))")
}

print("▶ Suite 1: 考勤周期与日历网格算法")
do {
    let nat = DateKeyHelper.cycleRange(anchorYear: 2026, anchorMonth: 11, cycleStartDay: 1)
    expect(nat.startKey == "2026-11-01" && nat.endKey == "2026-11-30" && nat.isNaturalMonth, "自然月范围 2026-11-01 ~ 2026-11-30")

    let custom = DateKeyHelper.cycleRange(anchorYear: 2026, anchorMonth: 11, cycleStartDay: 26)
    expect(custom.startKey == "2026-10-26" && custom.endKey == "2026-11-25" && !custom.isNaturalMonth, "自定义周期 26日起算 -> 10-26 ~ 11-25")

    let crossYear = DateKeyHelper.cycleRange(anchorYear: 2026, anchorMonth: 1, cycleStartDay: 26)
    expect(crossYear.startKey == "2025-12-26" && crossYear.endKey == "2026-01-25", "跨年自定义周期 2025-12-26 ~ 2026-01-25")

    let oct27 = DateKeyHelper.date(fromKey: "2026-10-27")!
    let anchor = DateKeyHelper.anchorYearMonth(for: oct27, cycleStartDay: 26)
    expect(anchor.year == 2026 && anchor.month == 11, "10月27日在26日起算下自动归属11月周期")

    let grid = DateKeyHelper.calendarGridDays(for: nat)
    expect(grid.count % 7 == 0 && grid.compactMap({ $0 }).count == 30, "日历网格为7的倍数且覆盖全部30天")
}

print("▶ Suite 2: 三种计薪/调休模式与跨夜计算")
do {
    let overnight = try OvertimeCalculator.calculateTimeRange(startTime: "22:30", endTime: "01:15", breakMinutes: 15)
    expect(overnight.crossesMidnight && overnight.durationMinutes == 150, "跨午夜 22:30->01:15 扣15分钟 = 150分钟")

    var caughtSame = false
    do {
        _ = try OvertimeCalculator.calculateTimeRange(startTime: "19:00", endTime: "19:00", breakMinutes: 0)
    } catch DomainError.sameStartAndEndTime {
        caughtSame = true
    }
    expect(caughtSame, "相同起止时间正确拦截")

    let cycle = DateKeyHelper.cycleRange(anchorYear: 2026, anchorMonth: 11, cycleStartDay: 1)
    let entries: [String: DailyEntry] = [
        "2026-11-02": DailyEntry(dateKey: "2026-11-02", overtimeMinutes: 120, rateType: .weekday, shiftTag: .dayShift, allowance: 20, note: "发版"),
        "2026-11-07": DailyEntry(dateKey: "2026-11-07", overtimeMinutes: 240, rateType: .weekend, shiftTag: .nightShift, deduction: 10),
        "2026-11-10": DailyEntry(dateKey: "2026-11-10", overtimeMinutes: 0, rateType: .weekday, shiftTag: .compOffUsed, compOffUsedMinutes: 240),
        // 上个月历史记录：用于测试跨月调休余额累计
        "2026-10-15": DailyEntry(dateKey: "2026-10-15", overtimeMinutes: 480, rateType: .weekend)
    ]

    // 1. 标准模式（自定义时薪 40 元）
    var std = AppSettings.default
    std.mode = .standard
    std.baseSalary = 5000
    std.useCustomHourlyRate = true
    std.customHourlyRate = 40
    std.fixedMonthlyAllowance = 300
    std.fixedMonthlyDeduction = 500

    let stdSum = OvertimeCalculator.summarize(entries: entries, cycle: cycle, settings: std)
    // 加班费 = 2h * 40 * 1.5 (120) + 4h * 40 * 2.0 (320) = 440
    // 预计到手 = 5000 + 440 + 300 + 20 - 500 - 10 = 5250
    expectApprox(stdSum.overtimePay, 440, "标准模式加班费计算精确")
    expectApprox(stdSum.estimatedTotalPay, 5250, "标准模式预计到手工资精确")

    // 2. 小时工模式（不叠加倍率，30元/h）
    var hourly = AppSettings.default
    hourly.mode = .hourly
    hourly.customHourlyRate = 30
    hourly.hourlyModeUsesMultipliers = false
    let hourlySum = OvertimeCalculator.summarize(entries: entries, cycle: cycle, settings: hourly)
    // 6h * 30 = 180, +20 补贴 -10 扣款 = 190
    expectApprox(hourlySum.overtimePay, 180, "小时工模式工时收入精确")
    expectApprox(hourlySum.estimatedTotalPay, 190, "小时工模式总收入含补贴扣款精确")

    // 3. 调休模式余额（历史 480m + 本月 360m - 已休 240m = 600m = 10h）
    var comp = AppSettings.default
    comp.mode = .compOff
    let compSum = OvertimeCalculator.summarize(entries: entries, cycle: cycle, settings: comp)
    expect(compSum.estimatedTotalPay == 0, "纯记调休模式隐藏金额为0")
    expect(compSum.allTimeRemainingCompOffMinutes == 600, "跨月累计剩余可调休分钟数精确（600m）")
}

print("▶ Suite 3: CSV 防注入导出、持久化存储、损坏降级与实时打卡")
do {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("OvertimeBarTest-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let storeURL = tempDir.appendingPathComponent("store.json")
    let store = OvertimeStore(fileURL: storeURL)

    // 批量写入
    store.batchApply(
        dateKeys: ["2026-11-02", "2026-11-03", "2026-11-07"],
        overtimeMinutes: 150,
        shiftTag: .dayShift,
        overrideRateType: nil,
        note: "=SUM(A1:A2)"
    )
    expect(store.snapshot.entries.count == 3, "批量写入3天记录成功")
    expect(store.entry(for: "2026-11-07")?.rateType == .weekend, "批量写入自动识别周六为周末倍率")

    // CSV 导出防公式注入
    let cycle = DateKeyHelper.cycleRange(anchorYear: 2026, anchorMonth: 11, cycleStartDay: 1)
    let csv = OvertimeCalculator.exportCSV(entries: store.snapshot.entries, cycle: cycle, settings: store.snapshot.settings)
    expect(csv.hasPrefix("\u{FEFF}"), "CSV 含 UTF-8 BOM")
    expect(csv.contains("\"'=SUM(A1:A2)\""), "CSV 备注成功转义防 Excel 公式注入")

    // 实时打卡：跨夜保存
    let startDt = DateKeyHelper.gregorian.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 23, minute: 30))!
    store.startTimer(now: startDt, rateType: .weekday, shiftTag: .nightShift, note: "值守")
    let committed = try store.stopAndCommitTimer(now: startDt.addingTimeInterval(90 * 60))
    expect(committed.overtimeMinutes == 90 && committed.crossesMidnight, "实时打卡跨夜90分钟准确入账")
    expect(store.snapshot.activeTimer == nil, "打卡提交后自动清空活动计时器")

    // JSON 导出与合并导入
    let backupData = try store.exportBackupData()
    let store2 = OvertimeStore(fileURL: tempDir.appendingPathComponent("store2.json"))
    store2.upsertEntry(DailyEntry(dateKey: "2026-11-20", overtimeMinutes: 60))
    let importRes = try store2.importBackupData(backupData, merge: true)
    expect(importRes.addedCount == 4 && importRes.totalCount == 5, "JSON 备份合并导入保留本地已有记录")

    // 损坏文件抢救降级
    let badURL = tempDir.appendingPathComponent("bad.json")
    try "{broken json!!!".write(to: badURL, atomically: true, encoding: .utf8)
    let recoveredStore = OvertimeStore(fileURL: badURL)
    expect(recoveredStore.snapshot.entries.isEmpty, "损坏的 store.json 安全降级不崩溃")
    let filesInDir = (try? FileManager.default.contentsOfDirectory(atPath: tempDir.path)) ?? []
    expect(filesInDir.contains(where: { $0.hasPrefix("store.corrupted.") }), "损坏文件自动备份留档")

    // 向后兼容：解码不含桌面小组件新字段的 v1.0 旧版 AppSettings JSON
    let legacyJson = """
    {
      "mode": "standard",
      "cycleStartDay": 26,
      "baseSalary": 8000,
      "useCustomHourlyRate": false,
      "customHourlyRate": 30,
      "weekdayMultiplier": 1.5,
      "weekendMultiplier": 2.0,
      "holidayMultiplier": 3.0,
      "hourlyModeUsesMultipliers": false,
      "hoursPerWorkday": 8.0,
      "monthlyHealthLimitHours": 36.0,
      "fixedMonthlyAllowance": 0,
      "fixedMonthlyDeduction": 0,
      "quickHourPresets": [1.0, 2.0, 3.0],
      "showHoursInMenuBar": true,
      "showMoneyOnCalendar": true,
      "showShiftBadgeOnCalendar": true
    }
    """
    let legacyDecoded = try JSONDecoder().decode(AppSettings.self, from: Data(legacyJson.utf8))
    expect(
        legacyDecoded.cycleStartDay == 26
            && legacyDecoded.showDesktopWidget == true
            && legacyDecoded.desktopWidgetSize == .medium
            && legacyDecoded.desktopWidgetAlwaysOnTop == false
            && abs(legacyDecoded.desktopWidgetOpacity - 0.32) < 0.001,
        "旧版 v1.0 设置 JSON 自动向后兼容桌面小组件与透明度默认值"
    )
}

print("▶ Suite 4: 开机自启 LaunchAgent 配置生成与转义")
do {
    let plist = LaunchAgentConfig.renderPlist(executablePath: "/Applications/安心记加班.app/Contents/MacOS/OvertimeBar")
    expect(plist.contains("<string>com.personal.overtimebar</string>"), "LaunchAgent Label 正确")
    expect(plist.contains("<string>/Applications/安心记加班.app/Contents/MacOS/OvertimeBar</string>"), "LaunchAgent 可执行文件路径正确")
    expect(plist.contains("<string>--background</string>"), "LaunchAgent 包含静默后台启动参数 --background")
    expect(plist.contains("<key>RunAtLoad</key>\n    <true/>"), "LaunchAgent 开启登录自动运行")
    expect(plist.contains("<key>KeepAlive</key>\n    <false/>"), "LaunchAgent 不强行复活手动退出的进程")

    let escaped = LaunchAgentConfig.renderPlist(executablePath: "/Users/a&b/<test>/OvertimeBar")
    expect(escaped.contains("/Users/a&amp;b/&lt;test&gt;/OvertimeBar"), "LaunchAgent 路径 XML 特殊字符正确转义")
}

print("\n测试汇总：通过 \(passed) 项，失败 \(failed) 项")
if failed > 0 {
    exit(1)
}
