import Foundation

public enum DomainError: LocalizedError, Equatable, Sendable {
    case invalidDateKey(String)
    case invalidTimeFormat(String)
    case sameStartAndEndTime
    case breakExceedsDuration(breakMinutes: Int, rawMinutes: Int)
    case timerTooShort
    case timerTooLong
    case invalidBackupData(String)

    public var errorDescription: String? {
        switch self {
        case .invalidDateKey(let k): return "无效日期：\(k)"
        case .invalidTimeFormat(let t): return "时间格式无效（需 HH:MM）：\(t)"
        case .sameStartAndEndTime: return "开始时间与结束时间不能相同"
        case .breakExceedsDuration(let b, let r): return "休息扣减（\(b) 分钟）必须小于总跨度（\(r) 分钟）"
        case .timerTooShort: return "计时不足 1 分钟，请继续计时或选择放弃"
        case .timerTooLong: return "单次计时超过 24 小时，请拆分日期手动记录"
        case .invalidBackupData(let msg): return "备份文件格式无效：\(msg)"
        }
    }
}

public struct TimeRangeResult: Equatable, Sendable {
    public let rawMinutes: Int
    public let durationMinutes: Int
    public let crossesMidnight: Bool
}

public enum DateKeyHelper {
    public static var gregorian: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        cal.firstWeekday = 2 // 周一为一周第一天
        return cal
    }

    public static func dateKey(from date: Date, calendar: Calendar = gregorian) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
    }

    public static func date(fromKey key: String, calendar: Calendar = gregorian) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]),
              (1...12).contains(m),
              (1...31).contains(d)
        else { return nil }

        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = 12 // 固定正午避免夏令时跨日漂移
        guard let dt = calendar.date(from: comps) else { return nil }
        let verify = calendar.dateComponents([.year, .month, .day], from: dt)
        guard verify.year == y, verify.month == m, verify.day == d else { return nil }
        return dt
    }

    public static func makeDate(year: Int, month: Int, day: Int, calendar: Calendar = gregorian) -> Date {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 12
        return calendar.date(from: comps) ?? Date()
    }

    public static func daysInMonth(year: Int, month: Int, calendar: Calendar = gregorian) -> Int {
        let first = makeDate(year: year, month: month, day: 1, calendar: calendar)
        return calendar.range(of: .day, in: .month, for: first)?.count ?? 30
    }

    /// 1 = 周日, 2 = 周一 ... 7 = 周六
    public static func weekday(for date: Date, calendar: Calendar = gregorian) -> Int {
        calendar.component(.weekday, from: date)
    }

    public static func weekdayChineseLabel(for date: Date, calendar: Calendar = gregorian) -> String {
        let labels = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let idx = weekday(for: date, calendar: calendar)
        return (1...7).contains(idx) ? labels[idx] : ""
    }

    /// 优先按国务院法定节假日/调休补班表判断默认倍率类型，未命中则按周六/周日判断
    public static func defaultRateType(for date: Date, calendar: Calendar = gregorian) -> OvertimeRateType {
        let key = dateKey(from: date, calendar: calendar)
        if let special = HolidayCalendar.info(forDateKey: key) {
            return special.recommendedRateType
        }
        let wd = weekday(for: date, calendar: calendar)
        return (wd == 1 || wd == 7) ? .weekend : .weekday
    }

    public static func defaultRateType(forDateKey key: String, calendar: Calendar = gregorian) -> OvertimeRateType {
        if let special = HolidayCalendar.info(forDateKey: key) {
            return special.recommendedRateType
        }
        guard let date = date(fromKey: key, calendar: calendar) else { return .weekday }
        let wd = weekday(for: date, calendar: calendar)
        return (wd == 1 || wd == 7) ? .weekend : .weekday
    }

    /// 判断某天是否为纯自然周末（不考虑调休，用于日历基础配色参考）
    public static func isNaturalWeekend(_ date: Date, calendar: Calendar = gregorian) -> Bool {
        let wd = weekday(for: date, calendar: calendar)
        return wd == 1 || wd == 7
    }

    /// 按天数偏移 dateKey（供键盘方向键切日与连录自动跳下一天使用）
    public static func shiftDateKey(_ key: String, byDays delta: Int, calendar: Calendar = gregorian) -> String? {
        guard let dt = date(fromKey: key, calendar: calendar),
              let shifted = calendar.date(byAdding: .day, value: delta, to: dt)
        else { return nil }
        return dateKey(from: shifted, calendar: calendar)
    }

    /// 根据“锚定年月”与“考勤周期起始日”计算周期范围。
    /// 例：startDay = 1 -> 2026-11-01 ~ 2026-11-30
    /// 例：startDay = 26 -> 2026-10-26 ~ 2026-11-25
    public static func cycleRange(
        anchorYear: Int,
        anchorMonth: Int,
        cycleStartDay: Int,
        calendar: Calendar = gregorian
    ) -> PayCycleRange {
        let clampedStart = min(28, max(1, cycleStartDay))
        if clampedStart == 1 {
            let start = makeDate(year: anchorYear, month: anchorMonth, day: 1, calendar: calendar)
            let lastDay = daysInMonth(year: anchorYear, month: anchorMonth, calendar: calendar)
            let end = makeDate(year: anchorYear, month: anchorMonth, day: lastDay, calendar: calendar)
            return PayCycleRange(
                anchorYear: anchorYear,
                anchorMonth: anchorMonth,
                startDate: start,
                endDate: end,
                startKey: dateKey(from: start, calendar: calendar),
                endKey: dateKey(from: end, calendar: calendar),
                isNaturalMonth: true
            )
        } else {
            let prevMonth = anchorMonth == 1 ? 12 : anchorMonth - 1
            let prevYear = anchorMonth == 1 ? anchorYear - 1 : anchorYear
            let startDay = min(clampedStart, daysInMonth(year: prevYear, month: prevMonth, calendar: calendar))
            let endDay = min(clampedStart - 1, daysInMonth(year: anchorYear, month: anchorMonth, calendar: calendar))
            let start = makeDate(year: prevYear, month: prevMonth, day: startDay, calendar: calendar)
            let end = makeDate(year: anchorYear, month: anchorMonth, day: endDay, calendar: calendar)
            return PayCycleRange(
                anchorYear: anchorYear,
                anchorMonth: anchorMonth,
                startDate: start,
                endDate: end,
                startKey: dateKey(from: start, calendar: calendar),
                endKey: dateKey(from: end, calendar: calendar),
                isNaturalMonth: false
            )
        }
    }

    /// 根据某一天反推出它所属的考勤锚定年月（例如 10 月 27 日在 26 日周期下属于“11 月”考勤周期）。
    public static func anchorYearMonth(
        for date: Date,
        cycleStartDay: Int,
        calendar: Calendar = gregorian
    ) -> (year: Int, month: Int) {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 2026
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        let clampedStart = min(28, max(1, cycleStartDay))
        if clampedStart > 1 && d >= clampedStart {
            return m == 12 ? (y + 1, 1) : (y, m + 1)
        }
        return (y, m)
    }

    public static func shiftYearMonth(year: Int, month: Int, delta: Int) -> (year: Int, month: Int) {
        let total = year * 12 + (month - 1) + delta
        let nextYear = Int(floor(Double(total) / 12.0))
        let nextMonth = ((total % 12) + 12) % 12 + 1
        return (nextYear, nextMonth)
    }

    /// 生成考勤周期的日历网格（每行 7 天，周一到周日，首尾按需填充占位 nil）。
    public static func calendarGridDays(for cycle: PayCycleRange, calendar: Calendar = gregorian) -> [Date?] {
        var result: [Date?] = []
        // Monday-based offset: Monday -> 0, Tuesday -> 1, ..., Sunday -> 6
        let startWd = weekday(for: cycle.startDate, calendar: calendar)
        let leadingEmpty = (startWd + 5) % 7
        for _ in 0..<leadingEmpty {
            result.append(nil)
        }

        var cursor = cycle.startDate
        while dateKey(from: cursor, calendar: calendar) <= cycle.endKey {
            result.append(cursor)
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }

        while result.count % 7 != 0 {
            result.append(nil)
        }
        return result
    }

    public static func allDates(in cycle: PayCycleRange, calendar: Calendar = gregorian) -> [Date] {
        calendarGridDays(for: cycle, calendar: calendar).compactMap { $0 }
    }
}

public enum OvertimeCalculator {
    public static func round2(_ value: Double) -> Double {
        (value * 100.0).rounded() / 100.0
    }

    public static func formatHours(_ minutes: Int) -> String {
        let hours = Double(minutes) / 60.0
        if minutes % 60 == 0 {
            return "\(minutes / 60)"
        }
        if minutes % 30 == 0 {
            return String(format: "%.1f", hours)
        }
        return String(format: "%.2f", hours)
    }

    public static func formatMoney(_ amount: Double) -> String {
        if abs(amount - amount.rounded()) < 0.005 {
            return String(format: "%.0f", amount)
        }
        return String(format: "%.2f", amount)
    }

    public static func parseTimeToMinutes(_ str: String) -> Int? {
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":")
        guard parts.count == 2,
              parts[0].count == 2, parts[1].count == 2,
              let h = Int(parts[0]),
              let m = Int(parts[1]),
              (0...23).contains(h),
              (0...59).contains(m)
        else { return nil }
        return h * 60 + m
    }

    public static func formatClockTime(from date: Date, calendar: Calendar = DateKeyHelper.gregorian) -> String {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
    }

    public static func calculateTimeRange(
        startTime: String,
        endTime: String,
        breakMinutes: Int = 0
    ) throws -> TimeRangeResult {
        guard let s = parseTimeToMinutes(startTime) else {
            throw DomainError.invalidTimeFormat(startTime)
        }
        guard let e = parseTimeToMinutes(endTime) else {
            throw DomainError.invalidTimeFormat(endTime)
        }
        guard s != e else {
            throw DomainError.sameStartAndEndTime
        }
        let crossesMidnight = e < s
        let raw = crossesMidnight ? (1440 - s + e) : (e - s)
        let clampedBreak = max(0, breakMinutes)
        guard clampedBreak < raw else {
            throw DomainError.breakExceedsDuration(breakMinutes: clampedBreak, rawMinutes: raw)
        }
        return TimeRangeResult(rawMinutes: raw, durationMinutes: raw - clampedBreak, crossesMidnight: crossesMidnight)
    }

    /// 计算指定分钟数的工时收入（标准模式算加班费；小时工模式算工时收入；调休模式返回 0）
    public static func payForMinutes(
        _ minutes: Int,
        rateType: OvertimeRateType,
        settings: AppSettings
    ) -> Double {
        guard minutes > 0 else { return 0 }
        let hours = Double(minutes) / 60.0
        switch settings.mode {
        case .compOff:
            return 0
        case .standard:
            return round2(hours * settings.effectiveHourlyRate * settings.multiplier(for: rateType))
        case .hourly:
            let mult = settings.hourlyModeUsesMultipliers ? settings.multiplier(for: rateType) : 1.0
            return round2(hours * settings.effectiveHourlyRate * mult)
        }
    }

    /// 计算单日工时收入（按单日截止时间 / 单日上限折算，不含月度上限切分）
    public static func payForEntry(_ entry: DailyEntry, settings: AppSettings) -> Double {
        guard entry.overtimeMinutes > 0, !entry.convertOvertimeToCompOff else { return 0 }
        let split = dailyCutoffSplit(for: entry, settings: settings)
        return payForMinutes(split.eligibleMinutes, rateType: entry.rateType, settings: settings)
    }

    /// 计算单日截止时刻（如 21:30）或平时单日上限（如 3h）对当天加班工时的切分：
    /// 1. 若记录含有效起止时间且配置了每日最晚计薪时间（如 21:30）：对所有日期（平时/周末/法定节假日）
    ///    截断晚于该时刻的时段，自动转调休且不占月度计薪上限；
    /// 2. 否则（如快捷点小时数）若为平时（工作日）且配置了平时单日计薪上限（如 3h）：
    ///    超过单日上限的部分自动转调休且不占月度计薪上限。
    public static func dailyCutoffSplit(
        for entry: DailyEntry,
        settings: AppSettings
    ) -> (eligibleMinutes: Int, dailyCutoffCompOffMinutes: Int) {
        guard entry.overtimeMinutes > 0, settings.mode != .compOff, !entry.convertOvertimeToCompOff else {
            return (0, 0)
        }

        if let sStr = entry.startTime,
           let eStr = entry.endTime,
           let cutoffStr = AppSettings.normalizedCutoffTime(settings.dailyPaidCutoffTime),
           let sMin = parseTimeToMinutes(sStr),
           let eMin = parseTimeToMinutes(eStr),
           let cutoffMin = parseTimeToMinutes(cutoffStr) {
            let rawEnd = (entry.crossesMidnight || eMin < sMin) ? (eMin + 1440) : eMin
            let rawBefore = max(0, min(rawEnd, cutoffMin) - sMin)
            let rawAfter = max(0, rawEnd - max(sMin, cutoffMin))
            let remainingBreak = max(0, entry.breakMinutes - rawBefore)
            let netAfter = max(0, rawAfter - remainingBreak)
            let cutoffCompOff = min(entry.overtimeMinutes, netAfter)
            return (entry.overtimeMinutes - cutoffCompOff, cutoffCompOff)
        }

        if entry.rateType == .weekday && settings.dailyWeekdayPaidCapHours > 0 {
            let capMin = Int((settings.dailyWeekdayPaidCapHours * 60.0).rounded())
            let eligible = min(entry.overtimeMinutes, capMin)
            return (eligible, entry.overtimeMinutes - eligible)
        }

        return (entry.overtimeMinutes, 0)
    }

    /// 按周期口径切分每一天的「计薪工时」与「转调休工时」：
    /// 1. 纯记调休模式：全部加班均转调休，不计加班费；
    /// 2. 单日手动勾选「转调休」：不计加班费、不占月度计薪上限，全额转调休；
    /// 3. 单日 21:30 截断 / 平时单日 3h 上限：超出的部分不算钱、直接转调休，且不占月度计薪上限（适用于所有日期）；
    /// 4. 设了月度计薪上限（如 36h / 60h）时：法定节假日(3x)的可计薪部分必算钱且计入当月上限，
    ///    其余平时/周末可计薪部分按日期升序累计至上限，超出部分不算钱并自动转入可调休余额。
    public static func allocateCycleEntries(
        _ cycleEntries: [DailyEntry],
        settings: AppSettings
    ) -> [String: EntryPayAllocation] {
        let sorted = cycleEntries
            .filter { $0.overtimeMinutes > 0 }
            .sorted { $0.dateKey < $1.dateKey }
        var map: [String: EntryPayAllocation] = [:]

        if settings.mode == .compOff {
            for e in sorted {
                map[e.dateKey] = EntryPayAllocation(
                    dateKey: e.dateKey,
                    totalOvertimeMinutes: e.overtimeMinutes,
                    paidMinutes: 0,
                    manualCompOffMinutes: 0,
                    dailyCutoffCompOffMinutes: 0,
                    overflowCompOffMinutes: e.overtimeMinutes,
                    pay: 0
                )
            }
            return map
        }

        var payable: [(entry: DailyEntry, eligibleMin: Int, dailyCutoffMin: Int)] = []
        for e in sorted {
            if e.convertOvertimeToCompOff {
                map[e.dateKey] = EntryPayAllocation(
                    dateKey: e.dateKey,
                    totalOvertimeMinutes: e.overtimeMinutes,
                    paidMinutes: 0,
                    manualCompOffMinutes: e.overtimeMinutes,
                    dailyCutoffCompOffMinutes: 0,
                    overflowCompOffMinutes: 0,
                    pay: 0
                )
            } else {
                let split = dailyCutoffSplit(for: e, settings: settings)
                payable.append((e, split.eligibleMinutes, split.dailyCutoffCompOffMinutes))
            }
        }

        let capMinutes = settings.monthlyPaidOvertimeCapHours > 0
            ? Int((settings.monthlyPaidOvertimeCapHours * 60.0).rounded())
            : 0

        if capMinutes <= 0 {
            for item in payable {
                map[item.entry.dateKey] = EntryPayAllocation(
                    dateKey: item.entry.dateKey,
                    totalOvertimeMinutes: item.entry.overtimeMinutes,
                    paidMinutes: item.eligibleMin,
                    manualCompOffMinutes: 0,
                    dailyCutoffCompOffMinutes: item.dailyCutoffMin,
                    overflowCompOffMinutes: 0,
                    pay: payForMinutes(item.eligibleMin, rateType: item.entry.rateType, settings: settings)
                )
            }
            return map
        }

        // 法定节假日(3x)的可计薪部分（21:30前）必算钱，并计入当月计薪上限额度
        var holidayPaidMinutes = 0
        for item in payable where item.entry.rateType == .holiday {
            holidayPaidMinutes += item.eligibleMin
            map[item.entry.dateKey] = EntryPayAllocation(
                dateKey: item.entry.dateKey,
                totalOvertimeMinutes: item.entry.overtimeMinutes,
                paidMinutes: item.eligibleMin,
                manualCompOffMinutes: 0,
                dailyCutoffCompOffMinutes: item.dailyCutoffMin,
                overflowCompOffMinutes: 0,
                pay: payForMinutes(item.eligibleMin, rateType: item.entry.rateType, settings: settings)
            )
        }

        // 平时/周末的可计薪部分按日期先后累计至剩余计薪额度，超出部分自动转调休
        var remainingCap = max(0, capMinutes - holidayPaidMinutes)
        for item in payable where item.entry.rateType != .holiday {
            let paidMin = min(item.eligibleMin, remainingCap)
            let overflowMin = item.eligibleMin - paidMin
            remainingCap -= paidMin
            map[item.entry.dateKey] = EntryPayAllocation(
                dateKey: item.entry.dateKey,
                totalOvertimeMinutes: item.entry.overtimeMinutes,
                paidMinutes: paidMin,
                manualCompOffMinutes: 0,
                dailyCutoffCompOffMinutes: item.dailyCutoffMin,
                overflowCompOffMinutes: overflowMin,
                pay: payForMinutes(paidMin, rateType: item.entry.rateType, settings: settings)
            )
        }

        return map
    }

    /// 获取指定考勤周期实际生效的费率配置（若该历史周期已锁定费率快照，则使用当期快照，防止涨薪篡改旧账单）
    public static func effectiveSettings(
        for cycle: PayCycleRange,
        globalSettings: AppSettings,
        cycleSnapshots: [String: CycleRateSnapshot] = [:]
    ) -> (settings: AppSettings, isLocked: Bool) {
        if let snap = cycleSnapshots[cycle.cycleKey] {
            return (globalSettings.applyingRateSnapshot(snap), true)
        }
        return (globalSettings, false)
    }

    public static func summarize(
        entries: [String: DailyEntry],
        cycle: PayCycleRange,
        settings globalSettings: AppSettings,
        cycleSnapshots: [String: CycleRateSnapshot] = [:]
    ) -> CycleSummary {
        let resolved = effectiveSettings(for: cycle, globalSettings: globalSettings, cycleSnapshots: cycleSnapshots)
        let settings = resolved.settings

        let cycleEntries = entries.values.filter { $0.dateKey >= cycle.startKey && $0.dateKey <= cycle.endKey }
        let allocations = allocateCycleEntries(cycleEntries, settings: settings)

        var totalMin = 0
        var paidMin = 0
        var manualCompEarned = 0
        var dailyCutoffCompEarned = 0
        var overflowCompEarned = 0
        var weekdayMin = 0
        var weekendMin = 0
        var holidayMin = 0
        var recordedDays = 0
        var leaveDays = 0
        var weightedHoursRaw = 0.0
        var overtimePayRaw = 0.0
        var dailyAllowance = 0.0
        var dailyDeduction = 0.0
        var cycleCompUsed = 0

        for entry in cycleEntries {
            if entry.overtimeMinutes > 0 {
                recordedDays += 1
                totalMin += entry.overtimeMinutes
                let alloc = allocations[entry.dateKey]
                let entryPaidMin = alloc?.paidMinutes ?? 0
                paidMin += entryPaidMin
                manualCompEarned += alloc?.manualCompOffMinutes ?? 0
                dailyCutoffCompEarned += alloc?.dailyCutoffCompOffMinutes ?? 0
                overflowCompEarned += alloc?.overflowCompOffMinutes ?? 0
                overtimePayRaw += alloc?.pay ?? 0

                let paidHours = Double(entryPaidMin) / 60.0
                let mult = settings.multiplier(for: entry.rateType)
                weightedHoursRaw += paidHours * mult

                switch entry.rateType {
                case .weekday: weekdayMin += entry.overtimeMinutes
                case .weekend: weekendMin += entry.overtimeMinutes
                case .holiday: holidayMin += entry.overtimeMinutes
                }
            }

            if entry.shiftTag == .leave {
                leaveDays += 1
            }

            cycleCompUsed += entry.compOffUsedMinutes
            dailyAllowance += entry.allowance
            dailyDeduction += entry.deduction
        }

        let cycleCompEarned = manualCompEarned + dailyCutoffCompEarned + overflowCompEarned

        // 跨周期精确累计「全部可调休池收入 - 全部已休调休」（严格遵守各历史周期自身的模式与计薪上限快照）
        var groupedByCycle: [String: (cycle: PayCycleRange, items: [DailyEntry])] = [:]
        var allTimeUsed = 0
        for entry in entries.values {
            allTimeUsed += entry.compOffUsedMinutes
            guard entry.overtimeMinutes > 0, let dt = DateKeyHelper.date(fromKey: entry.dateKey) else { continue }
            let anchor = DateKeyHelper.anchorYearMonth(for: dt, cycleStartDay: globalSettings.cycleStartDay)
            let cRange = DateKeyHelper.cycleRange(anchorYear: anchor.year, anchorMonth: anchor.month, cycleStartDay: globalSettings.cycleStartDay)
            if var bucket = groupedByCycle[cRange.cycleKey] {
                bucket.items.append(entry)
                groupedByCycle[cRange.cycleKey] = bucket
            } else {
                groupedByCycle[cRange.cycleKey] = (cRange, [entry])
            }
        }

        var allTimeEarned = 0
        for (_, bucket) in groupedByCycle {
            let eff = effectiveSettings(for: bucket.cycle, globalSettings: globalSettings, cycleSnapshots: cycleSnapshots).settings
            let allocs = allocateCycleEntries(bucket.items, settings: eff)
            for a in allocs.values {
                allTimeEarned += a.compOffEarnedMinutes
            }
        }

        let overtimePay = round2(overtimePayRaw)
        let allowanceTotal = round2(dailyAllowance)
        let deductionTotal = round2(dailyDeduction)

        let estimatedTotalPay: Double
        switch settings.mode {
        case .standard:
            estimatedTotalPay = round2(
                settings.baseSalary + overtimePay + settings.fixedMonthlyAllowance + allowanceTotal
                - settings.fixedMonthlyDeduction - deductionTotal
            )
        case .hourly:
            estimatedTotalPay = round2(
                overtimePay + settings.fixedMonthlyAllowance + allowanceTotal
                - settings.fixedMonthlyDeduction - deductionTotal
            )
        case .compOff:
            estimatedTotalPay = 0
        }

        let limitBaseHours = (settings.mode != .compOff && settings.monthlyPaidOvertimeCapHours > 0)
            ? settings.monthlyPaidOvertimeCapHours
            : settings.monthlyHealthLimitHours
        let limitMinutes = limitBaseHours * 60.0
        let ratio = limitMinutes > 0 ? Double(totalMin) / limitMinutes : 0
        let healthLevel: HealthLevel
        if ratio > 1.0 {
            healthLevel = .exceeded
        } else if ratio >= 0.8 {
            healthLevel = .warning
        } else {
            healthLevel = .normal
        }

        return CycleSummary(
            cycle: cycle,
            totalOvertimeMinutes: totalMin,
            paidOvertimeMinutes: paidMin,
            manualCompOffEarnedMinutes: manualCompEarned,
            dailyCutoffCompOffEarnedMinutes: dailyCutoffCompEarned,
            overflowCompOffEarnedMinutes: overflowCompEarned,
            paidCapHours: settings.mode == .compOff ? 0 : settings.monthlyPaidOvertimeCapHours,
            weekdayMinutes: weekdayMin,
            weekendMinutes: weekendMin,
            holidayMinutes: holidayMin,
            recordedDaysCount: recordedDays,
            leaveDaysCount: leaveDays,
            weightedHours: round2(weightedHoursRaw),
            overtimePay: overtimePay,
            dailyAllowanceTotal: allowanceTotal,
            dailyDeductionTotal: deductionTotal,
            estimatedTotalPay: estimatedTotalPay,
            cycleCompOffEarnedMinutes: cycleCompEarned,
            cycleCompOffUsedMinutes: cycleCompUsed,
            allTimeRemainingCompOffMinutes: allTimeEarned - allTimeUsed,
            healthUsageRatio: ratio,
            healthLevel: healthLevel,
            isRateLocked: resolved.isLocked,
            effectiveBaseSalary: settings.baseSalary,
            entryAllocations: allocations
        )
    }

    /// 获取当前周期内所有已记录的明细列表（按日期升序，供统计明细页对账展示）
    public static func recordedEntries(in cycle: PayCycleRange, entries: [String: DailyEntry]) -> [DailyEntry] {
        entries.values
            .filter { $0.dateKey >= cycle.startKey && $0.dateKey <= cycle.endKey && !$0.isEffectivelyEmpty }
            .sorted { $0.dateKey < $1.dateKey }
    }

    /// 生成近 N 个考勤周期的趋势数据（供统计页柱状图展示）
    public static func recentCyclesTrend(
        entries: [String: DailyEntry],
        anchorYear: Int,
        anchorMonth: Int,
        count: Int = 6,
        settings: AppSettings,
        cycleSnapshots: [String: CycleRateSnapshot] = [:]
    ) -> [CycleTrendPoint] {
        let safeCount = max(1, count)
        return (-(safeCount - 1)...0).map { offset in
            let ym = DateKeyHelper.shiftYearMonth(year: anchorYear, month: anchorMonth, delta: offset)
            let cycle = DateKeyHelper.cycleRange(anchorYear: ym.year, anchorMonth: ym.month, cycleStartDay: settings.cycleStartDay)
            let sum = summarize(entries: entries, cycle: cycle, settings: settings, cycleSnapshots: cycleSnapshots)
            return CycleTrendPoint(
                cycleKey: cycle.cycleKey,
                anchorYear: ym.year,
                anchorMonth: ym.month,
                shortLabel: "\(ym.month)月",
                totalMinutes: sum.totalOvertimeMinutes,
                overtimePay: sum.overtimePay,
                recordedDays: sum.recordedDaysCount
            )
        }
    }

    /// 汇总指定年份（1~12个锚定考勤月）的全年工时与加班费数据
    public static func summarizeYear(
        entries: [String: DailyEntry],
        year: Int,
        settings: AppSettings,
        cycleSnapshots: [String: CycleRateSnapshot] = [:]
    ) -> YearSummary {
        var totalMin = 0
        var weekdayMin = 0
        var weekendMin = 0
        var holidayMin = 0
        var recordedDays = 0
        var totalPay = 0.0
        var activeMonths = 0

        for month in 1...12 {
            let cycle = DateKeyHelper.cycleRange(anchorYear: year, anchorMonth: month, cycleStartDay: settings.cycleStartDay)
            let sum = summarize(entries: entries, cycle: cycle, settings: settings, cycleSnapshots: cycleSnapshots)
            if sum.totalOvertimeMinutes > 0 || sum.recordedDaysCount > 0 {
                activeMonths += 1
            }
            totalMin += sum.totalOvertimeMinutes
            weekdayMin += sum.weekdayMinutes
            weekendMin += sum.weekendMinutes
            holidayMin += sum.holidayMinutes
            recordedDays += sum.recordedDaysCount
            totalPay += sum.overtimePay
        }

        return YearSummary(
            year: year,
            totalMinutes: totalMin,
            weekdayMinutes: weekdayMin,
            weekendMinutes: weekendMin,
            holidayMinutes: holidayMin,
            recordedDaysCount: recordedDays,
            totalOvertimePay: round2(totalPay),
            activeMonthsCount: activeMonths
        )
    }

    public static func sanitizeCsvCell(_ raw: String) -> String {
        var value = raw
        if let first = value.first, ["=", "+", "-", "@", "\t", "\r"].contains(first) {
            value = "'" + value
        }
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }

    public static func exportCSV(
        entries: [String: DailyEntry],
        cycle: PayCycleRange,
        settings globalSettings: AppSettings,
        cycleSnapshots: [String: CycleRateSnapshot] = [:]
    ) -> String {
        let resolved = effectiveSettings(for: cycle, globalSettings: globalSettings, cycleSnapshots: cycleSnapshots)
        let settings = resolved.settings
        let summary = summarize(entries: entries, cycle: cycle, settings: globalSettings, cycleSnapshots: cycleSnapshots)

        let headers = [
            "日期", "星期", "节假日/补班", "班次/状态", "工时(小时)", "计薪工时(小时)", "转调休(小时)", "加班类型", "倍率",
            "当日收入/加班费(元)", "使用调休(小时)", "补贴(元)", "扣款(元)", "起止时间", "备注"
        ]

        let sorted = recordedEntries(in: cycle, entries: entries)

        var lines: [String] = [headers.map(sanitizeCsvCell).joined(separator: ",")]
        for entry in sorted {
            let dateObj = DateKeyHelper.date(fromKey: entry.dateKey)
            let weekdayLabel = dateObj.map { DateKeyHelper.weekdayChineseLabel(for: $0) } ?? ""
            let holidayTag = HolidayCalendar.info(forDateKey: entry.dateKey)?.name ?? ""
            let alloc = summary.entryAllocations[entry.dateKey]
            let paidMin = alloc?.paidMinutes ?? 0
            let compEarnedMin = alloc?.compOffEarnedMinutes ?? 0
            let hoursStr = String(format: "%.2f", Double(entry.overtimeMinutes) / 60.0)
            let paidHoursStr = String(format: "%.2f", Double(paidMin) / 60.0)
            let compEarnedStr = String(format: "%.2f", Double(compEarnedMin) / 60.0)
            let compUsedStr = String(format: "%.2f", Double(entry.compOffUsedMinutes) / 60.0)
            let mult = settings.multiplier(for: entry.rateType)
            let pay = alloc?.pay ?? 0
            let timeSpan: String
            if let s = entry.startTime, let e = entry.endTime {
                timeSpan = "\(s)-\(e)\(entry.crossesMidnight ? "(+1天)" : "")"
            } else {
                timeSpan = ""
            }
            let row = [
                entry.dateKey,
                weekdayLabel,
                holidayTag,
                entry.shiftTag.label,
                hoursStr,
                paidHoursStr,
                compEarnedStr,
                entry.rateType.label,
                String(format: "%.1fx", mult),
                String(format: "%.2f", pay),
                compUsedStr,
                String(format: "%.2f", entry.allowance),
                String(format: "%.2f", entry.deduction),
                timeSpan,
                entry.note
            ]
            lines.append(row.map(sanitizeCsvCell).joined(separator: ","))
        }

        // 底部汇总对账行（清晰标明考勤起止日期、总工时、计薪与转调休拆分及费率口径）
        lines.append(Array(repeating: "\"\"", count: headers.count).joined(separator: ","))
        var capParts: [String] = []
        if settings.mode != .compOff && settings.monthlyPaidOvertimeCapHours > 0 {
            capParts.append("月上限\(formatHours(Int((settings.monthlyPaidOvertimeCapHours * 60).rounded())))h")
        }
        if settings.mode != .compOff, let cutoff = AppSettings.normalizedCutoffTime(settings.dailyPaidCutoffTime) {
            capParts.append("最晚计薪\(cutoff)")
        }
        if settings.mode != .compOff && settings.dailyWeekdayPaidCapHours > 0 {
            capParts.append("平时日上限\(formatHours(Int((settings.dailyWeekdayPaidCapHours * 60).rounded())))h")
        }
        let capSuffix = capParts.isEmpty ? "" : "，\(capParts.joined(separator: "/"))"
        let rateBasis = resolved.isLocked
            ? "当期锁定快照(底薪¥\(formatMoney(settings.baseSalary))\(capSuffix))"
            : "当前设置估算(底薪¥\(formatMoney(settings.baseSalary))\(capSuffix))"
        let totalHoursStr = String(format: "%.2f", Double(summary.totalOvertimeMinutes) / 60.0)
        let paidHoursTotalStr = String(format: "%.2f", Double(summary.paidOvertimeMinutes) / 60.0)
        let compEarnedTotalStr = String(format: "%.2f", Double(summary.cycleCompOffEarnedMinutes) / 60.0)
        let splitDesc = "平时\(formatHours(summary.weekdayMinutes))h / 周末\(formatHours(summary.weekendMinutes))h / 节日\(formatHours(summary.holidayMinutes))h"
        let compUsedTotalStr = String(format: "%.2f", Double(summary.cycleCompOffUsedMinutes) / 60.0)
        let summaryNote: String
        switch settings.mode {
        case .standard:
            let remainStr = summary.cycleCompOffEarnedMinutes > 0 || summary.cycleCompOffUsedMinutes > 0
                ? "，累计可调休 \(formatHours(summary.allTimeRemainingCompOffMinutes))h"
                : ""
            summaryNote = "预计到手 ¥\(String(format: "%.2f", summary.estimatedTotalPay))（\(rateBasis)\(remainStr)）"
        case .hourly:
            summaryNote = "周期总收入 ¥\(String(format: "%.2f", summary.estimatedTotalPay))（小时工）"
        case .compOff:
            let remainDays = Double(summary.allTimeRemainingCompOffMinutes) / (settings.hoursPerWorkday * 60.0)
            summaryNote = String(format: "累计剩余可调休 %.2f 天", remainDays)
        }

        let summaryRow = [
            "周期合计",
            "\(cycle.startKey)至\(cycle.endKey)",
            "共\(summary.recordedDaysCount)天",
            settings.mode.shortTitle,
            totalHoursStr,
            paidHoursTotalStr,
            compEarnedTotalStr,
            splitDesc,
            "",
            String(format: "%.2f", summary.overtimePay),
            compUsedTotalStr,
            String(format: "%.2f", summary.dailyAllowanceTotal),
            String(format: "%.2f", summary.dailyDeductionTotal),
            "",
            summaryNote
        ]
        lines.append(summaryRow.map(sanitizeCsvCell).joined(separator: ","))

        // UTF-8 BOM 确保 macOS Numbers / Excel 打开中文无乱码
        return "\u{FEFF}" + lines.joined(separator: "\r\n")
    }
}
