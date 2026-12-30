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

print("▶ Suite 5: 跨端双向同步 LWW 合并、删除墓碑与扫码配对链接")
do {
    let t1 = Date(timeIntervalSince1970: 1_760_000_000)
    let t2 = t1.addingTimeInterval(600)
    let t3 = t2.addingTimeInterval(600)

    // 1. 双端分别修改不同日期 + 同一天按更新时间戳胜出 + 删除墓碑阻止已删记录复活
    var macSettings = AppSettings.default
    macSettings.baseSalary = 6000
    macSettings.desktopWidgetOpacity = 0.25
    macSettings.desktopWidgetX = 1120

    var phoneSettings = AppSettings.default
    phoneSettings.baseSalary = 9000
    phoneSettings.desktopWidgetOpacity = 0.85

    let localSnap = StoreSnapshot(
        settings: macSettings,
        settingsUpdatedAt: t1,
        entries: [
            "2026-11-01": DailyEntry(dateKey: "2026-11-01", overtimeMinutes: 120, note: "Mac记的", updatedAt: t1),
            "2026-11-02": DailyEntry(dateKey: "2026-11-02", overtimeMinutes: 60, note: "旧版", updatedAt: t1),
            "2026-11-03": DailyEntry(dateKey: "2026-11-03", overtimeMinutes: 90, note: "待删", updatedAt: t1)
        ],
        deletedEntryDates: [:],
        activeTimer: nil,
        activeTimerUpdatedAt: t1
    )

    let remoteSnap = StoreSnapshot(
        settings: phoneSettings,
        settingsUpdatedAt: t2,
        entries: [
            "2026-11-02": DailyEntry(dateKey: "2026-11-02", overtimeMinutes: 180, note: "iPhone新版", updatedAt: t2),
            "2026-11-04": DailyEntry(dateKey: "2026-11-04", overtimeMinutes: 150, note: "iPhone新增", updatedAt: t2)
        ],
        deletedEntryDates: [
            "2026-11-03": t3
        ],
        activeTimer: ActiveTimer(startedAt: t2, rateType: .weekday, note: "手机打卡中"),
        activeTimerUpdatedAt: t2
    )

    let mergeMac = OvertimeStore.mergeSnapshots(local: localSnap, remote: remoteSnap, preserveLocalDesktopLayout: true)
    expect(mergeMac.localChanged && mergeMac.remoteChanged, "双端各有新数据，识别为双向变更")
    expect(mergeMac.merged.entries["2026-11-01"]?.overtimeMinutes == 120, "保留 Mac 独有日期 11-01")
    expect(mergeMac.merged.entries["2026-11-04"]?.overtimeMinutes == 150, "合并 iPhone 新增日期 11-04")
    expect(mergeMac.merged.entries["2026-11-02"]?.overtimeMinutes == 180, "同一天 11-02 由更新时间戳较晚的 iPhone 胜出")
    expect(mergeMac.merged.entries["2026-11-03"] == nil && mergeMac.merged.deletedEntryDates["2026-11-03"] == t3, "iPhone 删除的 11-03 通过墓碑成功删除不复活")
    expect(mergeMac.merged.settings.baseSalary == 9000, "共享设置（底薪）采用较新的 iPhone 设置")
    expect(abs(mergeMac.merged.settings.desktopWidgetOpacity - 0.25) < 0.001 && mergeMac.merged.settings.desktopWidgetX == 1120, "Mac 端合并设置时保留本机桌面小组件透明度与坐标")
    expect(mergeMac.merged.activeTimer?.note == "手机打卡中", "实时计时器状态按最新时间戳同步")

    // 2. 删除后又重新记录同一天 -> 覆盖墓碑
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("OvertimeSyncTest-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tempDir) }
    let s = OvertimeStore(fileURL: tempDir.appendingPathComponent("store.json"))
    s.upsertEntry(DailyEntry(dateKey: "2026-11-12", overtimeMinutes: 60), now: t1)
    s.deleteEntry(for: "2026-11-12", now: t2)
    expect(s.snapshot.entries["2026-11-12"] == nil && s.snapshot.deletedEntryDates["2026-11-12"] == t2, "删除记录自动写入删除墓碑")
    s.upsertEntry(DailyEntry(dateKey: "2026-11-12", overtimeMinutes: 120), now: t3)
    expect(s.snapshot.entries["2026-11-12"]?.overtimeMinutes == 120 && s.snapshot.deletedEntryDates["2026-11-12"] == nil, "同日重新录入后自动清除墓碑")

    // 3. 配对二维码 URL 往返解析
    let cfg = GitHubSyncConfig(enabled: true, owner: "PPPPPPCJ", repo: "Over_Time_Calculator_Data", branch: "main", filePath: "store.json", token: "github_pat_test_123456")
    let pairURL = cfg.makePairingURL()
    expect(pairURL != nil && pairURL!.hasPrefix("overtimebar://pair?"), "生成有效的扫码配对 URL")
    let decodedCfg = GitHubSyncConfig.fromPairingURL(pairURL ?? "")
    expect(decodedCfg?.owner == "PPPPPPCJ" && decodedCfg?.repo == "Over_Time_Calculator_Data" && decodedCfg?.token == "github_pat_test_123456" && decodedCfg?.enabled == true, "扫码配对 URL 准确还原同步配置")

    // 4. 回归测试：新装 iPhone（默认设置 + distantPast）拉取旧版 Mac 存档（自定义底薪/倍率 + distantPast）时，必须正确同步设置
    var legacyCustomSettings = AppSettings.default
    legacyCustomSettings.baseSalary = 4500
    legacyCustomSettings.weekendMultiplier = 1.5
    let freshPhoneSnap = StoreSnapshot(settings: .default, settingsUpdatedAt: .distantPast)
    let legacyRemoteSnap = StoreSnapshot(exportedAt: t2, settings: legacyCustomSettings, settingsUpdatedAt: .distantPast)
    let legacyMerge = OvertimeStore.mergeSnapshots(local: freshPhoneSnap, remote: legacyRemoteSnap, preserveLocalDesktopLayout: false)
    expect(legacyMerge.localChanged && legacyMerge.merged.settings.baseSalary == 4500 && abs(legacyMerge.merged.settings.weekendMultiplier - 1.5) < 0.001, "全新设备拉取旧版无时间戳自定义设置时正确同步底薪与倍率")

    // 5. 回归测试：加载不含 settingsUpdatedAt 的旧版 store.json 时自动迁移补齐时间戳
    let legacyStoreURL = tempDir.appendingPathComponent("legacy_store.json")
    let legacyStoreJSON = """
    {
      "schemaVersion": 1,
      "exportedAt": "2026-12-01T03:01:41Z",
      "settings": {
        "mode": "standard",
        "cycleStartDay": 1,
        "baseSalary": 4500,
        "useCustomHourlyRate": false,
        "customHourlyRate": 30,
        "weekdayMultiplier": 1.5,
        "weekendMultiplier": 1.5,
        "holidayMultiplier": 3.0,
        "hourlyModeUsesMultipliers": false,
        "hoursPerWorkday": 8.0,
        "monthlyHealthLimitHours": 36.0,
        "fixedMonthlyAllowance": 0,
        "fixedMonthlyDeduction": 0,
        "quickHourPresets": [1.0, 2.0],
        "showHoursInMenuBar": true,
        "showMoneyOnCalendar": true,
        "showShiftBadgeOnCalendar": true
      },
      "entries": {}
    }
    """
    try legacyStoreJSON.write(to: legacyStoreURL, atomically: true, encoding: .utf8)
    let migratedStore = OvertimeStore(fileURL: legacyStoreURL)
    expect(migratedStore.snapshot.settings.baseSalary == 4500 && migratedStore.snapshot.settingsUpdatedAt > .distantPast, "加载旧版自定义设置存档时自动补齐 settingsUpdatedAt 时间戳")
}

print("▶ Suite 6: 国务院法定节假日/补班识别、涨薪历史锁定、统计报表与安全导入")
do {
    // 1. 2026 & 2027 法定 3 倍日、连休休息日与周末调休补班日自动识别
    expect(DateKeyHelper.defaultRateType(forDateKey: "2026-10-01") == .holiday, "2026 国庆节 10-01 自动识别为法定节假日 3x")
    expect(DateKeyHelper.defaultRateType(forDateKey: "2026-10-05") == .weekend, "2026 国庆连休 10-05 自动识别为休息日倍率")
    expect(DateKeyHelper.defaultRateType(forDateKey: "2026-10-10") == .weekday, "2026-10-10（周六调休补班）自动识别为平时工作日倍率")
    expect(DateKeyHelper.defaultRateType(forDateKey: "2027-01-31") == .weekday, "2027-01-31（周日春节补班）自动识别为平时工作日倍率")
    expect(DateKeyHelper.defaultRateType(forDateKey: "2027-02-05") == .holiday, "2027-02-05（除夕）自动识别为法定节假日 3x")

    // 2. 涨薪自动冻结历史考勤周期费率快照（不篡改旧账单）
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("OvertimeV14Test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tempDir) }
    let store = OvertimeStore(fileURL: tempDir.appendingPathComponent("store.json"))

    let julyTime = DateKeyHelper.makeDate(year: 2026, month: 7, day: 15)
    let decTime = DateKeyHelper.makeDate(year: 2026, month: 12, day: 5)

    var oldCfg = AppSettings.default
    oldCfg.baseSalary = 4500
    oldCfg.useCustomHourlyRate = true
    oldCfg.customHourlyRate = 30
    oldCfg.weekdayMultiplier = 1.5
    store.updateSettings(oldCfg, now: julyTime)
    store.upsertEntry(DailyEntry(dateKey: "2026-07-15", overtimeMinutes: 120, rateType: .weekday), now: julyTime)
    store.upsertEntry(DailyEntry(dateKey: "2026-12-03", overtimeMinutes: 120, rateType: .weekday), now: decTime)

    // 12月涨薪：底薪 4500 -> 6000，时薪 30 -> 50
    var raisedCfg = oldCfg
    raisedCfg.baseSalary = 6000
    raisedCfg.customHourlyRate = 50
    store.updateSettings(raisedCfg, now: decTime)

    let julyCycle = DateKeyHelper.cycleRange(anchorYear: 2026, anchorMonth: 7, cycleStartDay: 1)
    let decCycle = DateKeyHelper.cycleRange(anchorYear: 2026, anchorMonth: 12, cycleStartDay: 1)

    let julySum = OvertimeCalculator.summarize(
        entries: store.snapshot.entries,
        cycle: julyCycle,
        settings: store.snapshot.settings,
        cycleSnapshots: store.snapshot.cycleRateSnapshots
    )
    let decSum = OvertimeCalculator.summarize(
        entries: store.snapshot.entries,
        cycle: decCycle,
        settings: store.snapshot.settings,
        cycleSnapshots: store.snapshot.cycleRateSnapshots
    )

    // 7月锁定原费率：2h * 30 * 1.5 = 90，到手 4500 + 90 = 4590
    expect(julySum.isRateLocked && abs(julySum.overtimePay - 90) < 0.01 && abs(julySum.estimatedTotalPay - 4590) < 0.01, "涨薪后 7 月历史账单保持 4500 底薪原口径不被篡改")
    // 12月使用新费率：2h * 50 * 1.5 = 150，到手 6000 + 150 = 6150
    expect(!decSum.isRateLocked && abs(decSum.overtimePay - 150) < 0.01 && abs(decSum.estimatedTotalPay - 6150) < 0.01, "涨薪后当月 12 月账单采用 6000 新底薪计算")

    // 手动解锁 7 月重算验证
    store.refreshCycleRateToCurrent(cycleKey: "2026-07", now: decTime)
    let julyUnlocked = OvertimeCalculator.summarize(
        entries: store.snapshot.entries,
        cycle: julyCycle,
        settings: store.snapshot.settings,
        cycleSnapshots: store.snapshot.cycleRateSnapshots
    )
    expect(!julyUnlocked.isRateLocked && abs(julyUnlocked.overtimePay - 150) < 0.01, "手动点击按新费率重算后可更新指定月份")

    // 3. 年度统计与近 6 期趋势 + CSV 底部汇总行
    let yearSum = OvertimeCalculator.summarizeYear(entries: store.snapshot.entries, year: 2026, settings: store.snapshot.settings)
    expect(yearSum.totalMinutes == 240 && yearSum.activeMonthsCount == 2 && abs(yearSum.totalOvertimePay - 300) < 0.01, "年度汇总准确聚合全年工时与加班费")
    let trends = OvertimeCalculator.recentCyclesTrend(entries: store.snapshot.entries, anchorYear: 2026, anchorMonth: 12, count: 6, settings: store.snapshot.settings)
    expect(trends.count == 6 && trends.last?.totalMinutes == 120, "近 6 期趋势生成准确")

    let csv = OvertimeCalculator.exportCSV(entries: store.snapshot.entries, cycle: decCycle, settings: store.snapshot.settings)
    expect(csv.contains("\"周期合计\"") && csv.contains("2026-12-01至2026-12-31"), "CSV 底部包含周期范围与合计汇总行")

    // 4. 安全导入备份：不拿旧备份覆盖本地更新的同日记录，且生成 pre-import 备份文件
    let olderSnap = StoreSnapshot(
        exportedAt: julyTime,
        settings: oldCfg,
        settingsUpdatedAt: julyTime,
        entries: [
            "2026-12-03": DailyEntry(dateKey: "2026-12-03", overtimeMinutes: 30, updatedAt: julyTime),
            "2026-12-04": DailyEntry(dateKey: "2026-12-04", overtimeMinutes: 60, updatedAt: julyTime)
        ]
    )
    let olderData = try OvertimeStore.makeJSONEncoder().encode(olderSnap)
    let imp = try store.importBackupData(olderData, merge: true)
    expect(imp.addedCount == 1 && imp.updatedCount == 0 && store.entry(for: "2026-12-03")?.overtimeMinutes == 120, "合并旧备份时仅补缺省日期、不覆盖本地更新的同日记录")
    let dirFiles = (try? FileManager.default.contentsOfDirectory(atPath: tempDir.path)) ?? []
    expect(dirFiles.contains(where: { $0.hasPrefix("store.pre-import.") }), "导入前自动留存 pre-import 安全备份文件")
}

print("▶ Suite 7: 调休班次自动扣减撤销与手动调休保护（防误点丢余额）")
do {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("OvertimeCompOffGuard-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tempDir) }
    let store = OvertimeStore(fileURL: tempDir.appendingPathComponent("store.json"))
    var compSettings = AppSettings.default
    compSettings.mode = .compOff
    compSettings.hoursPerWorkday = 8.0
    store.updateSettings(compSettings)

    let cycle = DateKeyHelper.cycleRange(anchorYear: 2026, anchorMonth: 12, cycleStartDay: 1)

    // 1. 验收场景 A：已有 10h 调休余额 -> 误点「调休」自动扣 8h 变 2h -> 改回「正常」自动恢复 10h 且不留空记录
    store.upsertEntry(DailyEntry(dateKey: "2026-12-05", overtimeMinutes: 600, rateType: .weekend))
    let beforeSum = OvertimeCalculator.summarize(entries: store.snapshot.entries, cycle: cycle, settings: compSettings)
    expect(beforeSum.allTimeRemainingCompOffMinutes == 600, "初始调休余额为 10h（600m）")

    let misclickStart = DailyEntry(dateKey: "2026-12-08", rateType: .weekday)
    let toCompOff = misclickStart.transitioningShiftTag(to: .compOffUsed, defaultCompOffMinutes: 480)
    guard case let .applied(autoEntry, autoFilled, cleared1) = toCompOff else {
        fatalError("Expected applied outcome for auto-filled comp-off")
    }
    expect(autoFilled == 480 && cleared1 == 0 && autoEntry.compOffUsedMinutes == 480 && autoEntry.compOffUsedIsAutoFilled, "误点调休自动填入 8h 并标记为系统自动填入")
    store.upsertEntry(autoEntry)

    let afterMisclickSum = OvertimeCalculator.summarize(entries: store.snapshot.entries, cycle: cycle, settings: compSettings)
    expect(afterMisclickSum.allTimeRemainingCompOffMinutes == 120, "误点调休后余额扣减 8h 变为 2h（120m）")

    let revertToNormal = autoEntry.transitioningShiftTag(to: .normal, defaultCompOffMinutes: 480)
    guard case let .applied(revertedEntry, autoFilled2, cleared2) = revertToNormal else {
        fatalError("Expected applied outcome when reverting auto-filled comp-off")
    }
    expect(autoFilled2 == 0 && cleared2 == 480 && revertedEntry.compOffUsedMinutes == 0 && !revertedEntry.compOffUsedIsAutoFilled && revertedEntry.isEffectivelyEmpty, "改回正常自动撤销 8h 扣减且空记录自动清理")
    store.upsertEntry(revertedEntry)

    let restoredSum = OvertimeCalculator.summarize(entries: store.snapshot.entries, cycle: cycle, settings: compSettings)
    expect(restoredSum.allTimeRemainingCompOffMinutes == 600 && store.entry(for: "2026-12-08") == nil, "改回正常后余额完整恢复至 10h（600m）")

    // 2. 验收场景 B：用户手填 3h 调休 -> 标为调休 -> 改回正常时必须触发确认而非直接清空
    let manualBase = DailyEntry(dateKey: "2026-12-10", rateType: .weekday)
        .updatingExtras(compOffUsedMinutes: 180, allowance: 0, deduction: 0, note: "上午办事")
    expect(manualBase.compOffUsedMinutes == 180 && !manualBase.compOffUsedIsAutoFilled, "手动填写 3h 调休标记为手动录入")

    let taggedManual = manualBase.transitioningShiftTag(to: .compOffUsed, defaultCompOffMinutes: 480)
    guard case let .applied(manualTaggedEntry, autoFilledManual, _) = taggedManual else {
        fatalError("Expected applied outcome when tagging manual comp-off")
    }
    expect(autoFilledManual == 0 && manualTaggedEntry.compOffUsedMinutes == 180 && !manualTaggedEntry.compOffUsedIsAutoFilled, "已有手填 3h 时再点调休不覆盖且保持手动标记")

    let revokeManual = manualTaggedEntry.transitioningShiftTag(to: .normal, defaultCompOffMinutes: 480)
    expect(revokeManual == .needsManualCompOffConfirmation(targetTag: .normal, manualCompOffMinutes: 180), "撤销手填 3h 的调休班次时要求用户确认防止误删")

    let keptEntry = manualTaggedEntry.resolvingManualCompOffShiftChange(to: .normal, keepManualCompOff: true)
    expect(keptEntry.shiftTag == .normal && keptEntry.compOffUsedMinutes == 180 && !keptEntry.compOffUsedIsAutoFilled, "确认选择保留时保留 3h 调休扣减")

    let clearedManualEntry = manualTaggedEntry.resolvingManualCompOffShiftChange(to: .normal, keepManualCompOff: false)
    expect(clearedManualEntry.shiftTag == .normal && clearedManualEntry.compOffUsedMinutes == 0, "确认选择清空时清除 3h 调休扣减")

    // 3. 验收场景 C：先自动填 8h -> 用户手动改成 3h -> 再改回正常时转为手动保护需确认
    let editedToManual = autoEntry.updatingExtras(compOffUsedMinutes: 180, allowance: 0, deduction: 0, note: "半天调休")
    expect(editedToManual.compOffUsedMinutes == 180 && !editedToManual.compOffUsedIsAutoFilled, "修改自动填入的 8h 为 3h 后自动升级为手动保护")
    expect(editedToManual.transitioningShiftTag(to: .normal, defaultCompOffMinutes: 480) == .needsManualCompOffConfirmation(targetTag: .normal, manualCompOffMinutes: 180), "改成 3h 后撤销班次触发确认弹窗")

    // 4. 验收场景 D：先自动填 8h -> 仅加备注未动时长 -> 改回请假仍自动撤销 8h 且保留备注
    let noteOnlyEntry = autoEntry.updatingExtras(compOffUsedMinutes: 480, allowance: 0, deduction: 0, note: "看牙")
    expect(noteOnlyEntry.compOffUsedIsAutoFilled && noteOnlyEntry.note == "看牙", "仅补填备注未改时长时保留自动填入标记")
    guard case let .applied(leaveEntry, _, clearedLeave) = noteOnlyEntry.transitioningShiftTag(to: .leave, defaultCompOffMinutes: 480) else {
        fatalError("Expected applied outcome when reverting untouched auto comp-off with note")
    }
    expect(clearedLeave == 480 && leaveEntry.shiftTag == .leave && leaveEntry.compOffUsedMinutes == 0 && leaveEntry.note == "看牙", "改回请假自动撤销 8h 同时完整保留备注")

    // 5. 验收场景 E：旧版 v1.4.2 存档缺少 compOffUsedIsAutoFilled 字段 -> 默认视为手动保护，不静默删除历史记录
    let legacyEntryJSON = """
    {
      "dateKey": "2026-11-10",
      "overtimeMinutes": 180,
      "rateType": "weekday",
      "shiftTag": "compOffUsed",
      "compOffUsedMinutes": 210,
      "crossesMidnight": false,
      "breakMinutes": 0,
      "allowance": 0,
      "deduction": 0,
      "note": "历史调休",
      "updatedAt": "2026-11-10T12:00:00Z"
    }
    """
    let decodedLegacy = try OvertimeStore.makeJSONDecoder().decode(DailyEntry.self, from: Data(legacyEntryJSON.utf8))
    expect(decodedLegacy.compOffUsedMinutes == 210 && !decodedLegacy.compOffUsedIsAutoFilled, "旧版无标记存档解码后默认按手动调休受保护")
    expect(decodedLegacy.transitioningShiftTag(to: .normal, defaultCompOffMinutes: 480) == .needsManualCompOffConfirmation(targetTag: .normal, manualCompOffMinutes: 210), "旧版历史调休撤销班次时安全弹窗确认不误删")

    // 6. 验收场景 F：批量覆写将自动调休日改回正常时一并清除自动扣减，但不误伤手填调休
    store.upsertEntry(autoEntry) // 2026-12-08 auto 8h
    store.upsertEntry(manualTaggedEntry) // 2026-12-10 manual 3h
    store.batchApply(dateKeys: ["2026-12-08", "2026-12-10"], overtimeMinutes: 120, shiftTag: .normal, overrideRateType: nil, note: "")
    expect(store.entry(for: "2026-12-08")?.compOffUsedMinutes == 0, "批量覆写改回正常时清除系统自动扣减")
    expect(store.entry(for: "2026-12-10")?.compOffUsedMinutes == 180, "批量覆写改回正常时保留用户手填的 3h 调休")
}

// ============================================================
// MARK: - Suite 8: 月度计薪上限（36h/60h）、法定节假日优先计薪与转调休核算
// ============================================================
print("▶ Suite 8: 月度计薪上限（36h/60h）、法定节假日必算钱与转调休核算")
do {
    var baseCfg = AppSettings.default
    baseCfg.mode = .standard
    baseCfg.cycleStartDay = 1
    baseCfg.baseSalary = 5000
    baseCfg.useCustomHourlyRate = true
    baseCfg.customHourlyRate = 50
    baseCfg.weekdayMultiplier = 1.5
    baseCfg.weekendMultiplier = 2.0
    baseCfg.holidayMultiplier = 3.0
    baseCfg.hoursPerWorkday = 8.0
    baseCfg.monthlyPaidOvertimeCapHours = 36.0
    let decCycle = DateKeyHelper.cycleRange(anchorYear: 2026, anchorMonth: 12, cycleStartDay: 1)

    // 1. 36h 上限：累计 42h（前 8 天每天 4h 平时=32h + 第 9 天 6h 平时(跨线拆为4h计薪+2h转调) + 第 10 天 4h 周末(全转调)）
    var entries1: [String: DailyEntry] = [:]
    for day in 1...8 {
        let key = String(format: "2026-12-%02d", day)
        entries1[key] = DailyEntry(dateKey: key, overtimeMinutes: 240, rateType: .weekday)
    }
    entries1["2026-12-09"] = DailyEntry(dateKey: "2026-12-09", overtimeMinutes: 360, rateType: .weekday)
    entries1["2026-12-12"] = DailyEntry(dateKey: "2026-12-12", overtimeMinutes: 240, rateType: .weekend)

    let sum1 = OvertimeCalculator.summarize(entries: entries1, cycle: decCycle, settings: baseCfg)
    expect(sum1.totalOvertimeMinutes == 42 * 60, "总加班工时仍完整保留为 42h")
    expect(sum1.paidOvertimeMinutes == 36 * 60, "计薪工时严格封顶 36h")
    expect(sum1.overflowCompOffEarnedMinutes == 6 * 60, "超额 6h 自动转入可调休池")
    expectApprox(sum1.overtimePay, 36.0 * 50.0 * 1.5, "36h 全部按平时 1.5x 算加班费（2700元）")
    expect(sum1.allTimeRemainingCompOffMinutes == 6 * 60, "累计可调休余额仅计未付钱的 6h（不重复计算已付钱的 36h）")

    let splitAlloc = sum1.entryAllocations["2026-12-09"]
    expect(splitAlloc?.paidMinutes == 240 && splitAlloc?.overflowCompOffMinutes == 120 && splitAlloc?.isPartiallyConvertedToCompOff == true, "跨上限边界日精准拆分为 4h 计薪 + 2h 自动转调")
    let fullOverflow = sum1.entryAllocations["2026-12-12"]
    expect(fullOverflow?.paidMinutes == 0 && fullOverflow?.overflowCompOffMinutes == 240 && fullOverflow?.pay == 0 && fullOverflow?.isFullyConvertedToCompOff == true, "超过上限后的周末 4h 全额转调休且加班费为 0")

    // 2. 法定节假日(3x)必算钱且占当月上限额度：即使排在月底 12-30 加 8h，也必须优先全额 3x 计薪
    var entries2: [String: DailyEntry] = [:]
    // 平时 34h：12-01..12-08 每天 4h(32h) + 12-09 2h
    for day in 1...8 {
        let key = String(format: "2026-12-%02d", day)
        entries2[key] = DailyEntry(dateKey: key, overtimeMinutes: 240, rateType: .weekday)
    }
    entries2["2026-12-09"] = DailyEntry(dateKey: "2026-12-09", overtimeMinutes: 120, rateType: .weekday)
    entries2["2026-12-30"] = DailyEntry(dateKey: "2026-12-30", overtimeMinutes: 480, rateType: .holiday)

    let sum2 = OvertimeCalculator.summarize(entries: entries2, cycle: decCycle, settings: baseCfg)
    let holAlloc = sum2.entryAllocations["2026-12-30"]
    expect(holAlloc?.paidMinutes == 480 && holAlloc?.overflowCompOffMinutes == 0, "月底法定节假日 8h 必算钱不转调休")
    expectApprox(holAlloc?.pay ?? 0, 8.0 * 50.0 * 3.0, "法定节假日 8h 按 3x 全额计薪（1200元）")
    expect(sum2.paidOvertimeMinutes == 36 * 60 && sum2.overflowCompOffEarnedMinutes == 6 * 60, "剩余 28h 额度分配给平时前 28h，其余 6h 自动转调休")
    expectApprox(sum2.overtimePay, 1200.0 + 28.0 * 50.0 * 1.5, "总加班费 = 节日8h(1200) + 平时28h(2100) = 3300")

    // 3. 60h 上限档位验证
    var cap60Cfg = baseCfg
    cap60Cfg.monthlyPaidOvertimeCapHours = 60.0
    var entries60: [String: DailyEntry] = [:]
    for day in 1...13 {
        let key = String(format: "2026-12-%02d", day)
        entries60[key] = DailyEntry(dateKey: key, overtimeMinutes: 300, rateType: .weekday) // 13 * 5h = 65h
    }
    let sum60 = OvertimeCalculator.summarize(entries: entries60, cycle: decCycle, settings: cap60Cfg)
    expect(sum60.paidOvertimeMinutes == 60 * 60 && sum60.overflowCompOffEarnedMinutes == 5 * 60, "60h 上限下 65h 精准拆分为 60h 计薪 + 5h 超额转调")

    // 4. 单日手动勾选「转调休」：不算加班费，且不占 36h 计薪上限
    var entriesManual: [String: DailyEntry] = [:]
    entriesManual["2026-12-01"] = DailyEntry(dateKey: "2026-12-01", overtimeMinutes: 240, rateType: .weekday, convertOvertimeToCompOff: true)
    for day in 2...10 {
        let key = String(format: "2026-12-%02d", day)
        entriesManual[key] = DailyEntry(dateKey: key, overtimeMinutes: 240, rateType: .weekday) // 9 * 4h = 36h
    }
    let sumManual = OvertimeCalculator.summarize(entries: entriesManual, cycle: decCycle, settings: baseCfg)
    expect(sumManual.paidOvertimeMinutes == 36 * 60, "手动转调日不占用 36h 计薪上限，其余 36h 全部计薪")
    expect(sumManual.manualCompOffEarnedMinutes == 240 && sumManual.overflowCompOffEarnedMinutes == 0, "手动转调 4h 记入 manualCompOffEarnedMinutes 且无超额溢出")
    expect(sumManual.entryAllocations["2026-12-01"]?.pay == 0, "手动转调日加班费为 0")

    // 5. 跨月可调休余额尊重历史周期的上限快照（11月锁36h上限溢4h，12月切60h上限记40h并休2h -> 净余2h）
    var multiEntries: [String: DailyEntry] = [:]
    for day in 1...10 {
        multiEntries[String(format: "2026-11-%02d", day)] = DailyEntry(dateKey: String(format: "2026-11-%02d", day), overtimeMinutes: 240, rateType: .weekday) // 40h
        multiEntries[String(format: "2026-12-%02d", day)] = DailyEntry(dateKey: String(format: "2026-12-%02d", day), overtimeMinutes: 240, rateType: .weekday) // 40h
    }
    multiEntries["2026-12-15"] = DailyEntry(dateKey: "2026-12-15", shiftTag: .compOffUsed, compOffUsedMinutes: 120)
    let novLockedSnap = baseCfg.toRateSnapshot() // 36h cap
    let decMultiSum = OvertimeCalculator.summarize(
        entries: multiEntries,
        cycle: decCycle,
        settings: cap60Cfg,
        cycleSnapshots: ["2026-11": novLockedSnap]
    )
    expect(decMultiSum.allTimeRemainingCompOffMinutes == 120, "跨月可调休净余精确（11月锁36h溢4h - 12月已休2h = 2h）")

    // 6. 旧版 CycleRateSnapshot 无 monthlyPaidOvertimeCapHours 字段兼容解码
    let legacySnapJSON = """
    {
      "mode": "standard",
      "baseSalary": 6000,
      "useCustomHourlyRate": false,
      "customHourlyRate": 30,
      "weekdayMultiplier": 1.5,
      "weekendMultiplier": 2.0,
      "holidayMultiplier": 3.0,
      "hourlyModeUsesMultipliers": false,
      "hoursPerWorkday": 8.0,
      "fixedMonthlyAllowance": 0,
      "fixedMonthlyDeduction": 0,
      "lockedAt": "2026-11-01T00:00:00Z"
    }
    """
    let decodedSnap = try OvertimeStore.makeJSONDecoder().decode(CycleRateSnapshot.self, from: Data(legacySnapJSON.utf8))
    expect(decodedSnap.monthlyPaidOvertimeCapHours == 0.0, "旧版历史费率快照缺失上限字段时兼容解码为 0（不限）")

    // 7. CSV 导出包含计薪工时与转调休拆解列
    let csvOut = OvertimeCalculator.exportCSV(entries: entries1, cycle: decCycle, settings: baseCfg)
    expect(csvOut.contains("\"计薪工时(小时)\"") && csvOut.contains("\"转调休(小时)\""), "CSV 表头包含计薪工时与转调休列")
    expect(csvOut.contains("\"2700.00\"") && csvOut.contains("\"6.00\""), "CSV 汇总准确输出封顶加班费与转调休总小时")
}

// ============================================================
// MARK: - Suite 9: 每日 21:30 最晚计薪截断与平时单日 3h 计薪上限
// ============================================================
print("▶ Suite 9: 每日 21:30 最晚计薪截断、平时单日 3h 上限与月上限协同")
do {
    var cfg = AppSettings.default
    cfg.mode = .standard
    cfg.cycleStartDay = 1
    cfg.baseSalary = 5000
    cfg.useCustomHourlyRate = true
    cfg.customHourlyRate = 50
    cfg.weekdayMultiplier = 1.5
    cfg.weekendMultiplier = 2.0
    cfg.holidayMultiplier = 3.0
    cfg.monthlyPaidOvertimeCapHours = 36.0
    cfg.dailyPaidCutoffTime = "21:30"
    cfg.dailyWeekdayPaidCapHours = 3.0

    let dec = DateKeyHelper.cycleRange(anchorYear: 2026, anchorMonth: 12, cycleStartDay: 1)

    // 1. 平时起止时间 18:30-23:00 (4.5h) -> 3h 计薪 + 1.5h 21:30后转调
    let wdLate = DailyEntry(dateKey: "2026-12-01", overtimeMinutes: 270, rateType: .weekday, startTime: "18:30", endTime: "23:00")
    let s1 = OvertimeCalculator.dailyCutoffSplit(for: wdLate, settings: cfg)
    expect(s1.eligibleMinutes == 180 && s1.dailyCutoffCompOffMinutes == 90, "平时 18:30-23:00 精准切分为 3h 计薪 + 1.5h 转调休")

    // 2. 跨夜 18:30-01:00 (6.5h) -> 3h 计薪 + 3.5h 转调休
    let wdOvernight = DailyEntry(dateKey: "2026-12-02", overtimeMinutes: 390, rateType: .weekday, startTime: "18:30", endTime: "01:00", crossesMidnight: true)
    let s2 = OvertimeCalculator.dailyCutoffSplit(for: wdOvernight, settings: cfg)
    expect(s2.eligibleMinutes == 180 && s2.dailyCutoffCompOffMinutes == 210, "平时跨夜 18:30-01:00 切分为 3h 计薪 + 3.5h 转调休")

    // 3. 纯 21:30 后段 22:00-00:30 休15分 (2.25h) -> 0h 计薪 + 2.25h 全转调休
    let pureLate = DailyEntry(dateKey: "2026-12-03", overtimeMinutes: 135, rateType: .weekday, startTime: "22:00", endTime: "00:30", crossesMidnight: true, breakMinutes: 15)
    let s3 = OvertimeCalculator.dailyCutoffSplit(for: pureLate, settings: cfg)
    expect(s3.eligibleMinutes == 0 && s3.dailyCutoffCompOffMinutes == 135, "22:00-00:30 全段在 21:30 后 -> 0h 计薪 + 2.25h 全转调休")

    // 4. 含晚休 18:00-22:30 休30分 (净4h) -> 晚休优先扣在 21:30 前 -> 3h 计薪 + 1h 转调
    let dinnerBreak = DailyEntry(dateKey: "2026-12-04", overtimeMinutes: 240, rateType: .weekday, startTime: "18:00", endTime: "22:30", breakMinutes: 30)
    let s4 = OvertimeCalculator.dailyCutoffSplit(for: dinnerBreak, settings: cfg)
    expect(s4.eligibleMinutes == 180 && s4.dailyCutoffCompOffMinutes == 60, "18:00-22:30 扣30分晚休 -> 3h 计薪 + 1h 21:30后转调")

    // 5. 周末白天 09:00-18:00 休60分 (8h) 全额计薪；周末晚加 09:00-23:00 休60分 (13h) -> 11.5h 计薪 + 1.5h 转调
    let weDay = DailyEntry(dateKey: "2026-12-05", overtimeMinutes: 480, rateType: .weekend, startTime: "09:00", endTime: "18:00", breakMinutes: 60)
    let s5a = OvertimeCalculator.dailyCutoffSplit(for: weDay, settings: cfg)
    expect(s5a.eligibleMinutes == 480 && s5a.dailyCutoffCompOffMinutes == 0, "周末白天 09:00-18:00 全额 8h 计薪")

    let weLate = DailyEntry(dateKey: "2026-12-06", overtimeMinutes: 780, rateType: .weekend, startTime: "09:00", endTime: "23:00", breakMinutes: 60)
    let s5b = OvertimeCalculator.dailyCutoffSplit(for: weLate, settings: cfg)
    expect(s5b.eligibleMinutes == 690 && s5b.dailyCutoffCompOffMinutes == 90, "周末 09:00-23:00 超过 21:30 的 1.5h 自动转调休")

    // 6. 法定节假日(3x) 09:00-22:30 休60分 (12.5h) -> 21:30 前 11.5h 按 3x 必算钱，21:30 后 1h 转调休
    let holLate = DailyEntry(dateKey: "2026-12-30", overtimeMinutes: 750, rateType: .holiday, startTime: "09:00", endTime: "22:30", breakMinutes: 60)
    let holSum = OvertimeCalculator.summarize(entries: ["2026-12-30": holLate], cycle: dec, settings: cfg)
    let holAlloc = holSum.entryAllocations["2026-12-30"]
    expect(holAlloc?.paidMinutes == 690 && holAlloc?.dailyCutoffCompOffMinutes == 60, "法定节假日超过 21:30 的 1h 同样转调休，21:30 前 11.5h 全额 3x 计薪")
    expectApprox(holAlloc?.pay ?? 0, 11.5 * 50.0 * 3.0, "法定节假日 21:30 前 11.5h 加班费精准（1725元）")

    // 7. 快捷选（无起止时间）：平时 +4.5h -> 3h 计薪 + 1.5h 转调；周末 +8h 不受平时 3h 限制
    let quickWd = DailyEntry(dateKey: "2026-12-08", overtimeMinutes: 270, rateType: .weekday)
    let quickWe = DailyEntry(dateKey: "2026-12-12", overtimeMinutes: 480, rateType: .weekend)
    let sq1 = OvertimeCalculator.dailyCutoffSplit(for: quickWd, settings: cfg)
    let sq2 = OvertimeCalculator.dailyCutoffSplit(for: quickWe, settings: cfg)
    expect(sq1.eligibleMinutes == 180 && sq1.dailyCutoffCompOffMinutes == 90, "平时快捷选 4.5h 按单日 3h 封顶，超出 1.5h 转调休")
    expect(sq2.eligibleMinutes == 480 && sq2.dailyCutoffCompOffMinutes == 0, "周末快捷选 8h 不受平时 3h 封顶影响")

    // 8. 协同月度 36h 上限：12 个工作日每天快捷选 4.5h（共 54h）-> 超单日 18h 不占月上限，12 天每天 3h = 36h 全额计薪！
    var twelveDays: [String: DailyEntry] = [:]
    for d in 1...12 {
        let k = String(format: "2026-12-%02d", d)
        twelveDays[k] = DailyEntry(dateKey: k, overtimeMinutes: 270, rateType: .weekday)
    }
    let twelveSum = OvertimeCalculator.summarize(entries: twelveDays, cycle: dec, settings: cfg)
    expect(twelveSum.totalOvertimeMinutes == 54 * 60 && twelveSum.paidOvertimeMinutes == 36 * 60, "12天×4.5h：每日超日限的 1.5h 不占月度 36h 上限，36h 完整计薪")
    expect(twelveSum.dailyCutoffCompOffEarnedMinutes == 18 * 60 && twelveSum.overflowCompOffEarnedMinutes == 0, "18h 精准记入 dailyCutoffCompOffEarnedMinutes，月超溢出为 0")
    expect(twelveSum.allTimeRemainingCompOffMinutes == 18 * 60, "可调休净余额准确累加至 18h")
}

print("\n测试汇总：通过 \(passed) 项，失败 \(failed) 项")
if failed > 0 {
    exit(1)
}
