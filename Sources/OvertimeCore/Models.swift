import Foundation

public enum AccountingMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case standard
    case hourly
    case compOff

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .standard: return "标准工时（底薪+加班）"
        case .hourly: return "小时工 / 临时工"
        case .compOff: return "纯记调休"
        }
    }

    public var shortTitle: String {
        switch self {
        case .standard: return "标准工时"
        case .hourly: return "小时工"
        case .compOff: return "记调休"
        }
    }

    public var summaryDescription: String {
        switch self {
        case .standard: return "月底薪自动换算时薪，按倍率汇总加班费与预计到手工资"
        case .hourly: return "直接按小时单价乘以工时计算每日与本周期总收入"
        case .compOff: return "隐藏金额，专注统计加班小时、可调休天数与调休余额"
        }
    }
}

public enum OvertimeRateType: String, Codable, CaseIterable, Sendable, Identifiable {
    case weekday
    case weekend
    case holiday

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .weekday: return "工作日"
        case .weekend: return "周末"
        case .holiday: return "节假日"
        }
    }

    public var shortLabel: String {
        switch self {
        case .weekday: return "平时"
        case .weekend: return "周末"
        case .holiday: return "节日"
        }
    }
}

public enum ShiftTag: String, Codable, CaseIterable, Sendable, Identifiable {
    case normal
    case dayShift
    case nightShift
    case leave
    case compOffUsed
    case rest

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .normal: return "正常"
        case .dayShift: return "白班"
        case .nightShift: return "夜班"
        case .leave: return "请假"
        case .compOffUsed: return "调休"
        case .rest: return "休息"
        }
    }

    public var badgeText: String? {
        switch self {
        case .normal: return nil
        case .dayShift: return "白"
        case .nightShift: return "夜"
        case .leave: return "假"
        case .compOffUsed: return "调"
        case .rest: return "休"
        }
    }
}

public enum HealthLevel: String, Sendable {
    case normal
    case warning
    case exceeded
}

public enum DesktopWidgetSize: String, Codable, CaseIterable, Sendable, Identifiable {
    case small
    case medium

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .small: return "小卡片（紧凑）"
        case .medium: return "中卡片（含快捷打卡）"
        }
    }

    public var width: Double {
        switch self {
        case .small: return 176
        case .medium: return 360
        }
    }

    public var height: Double {
        176
    }
}

public enum ShiftTagChangeOutcome: Equatable, Sendable {
    case applied(entry: DailyEntry, autoFilledCompOffMinutes: Int, clearedAutoCompOffMinutes: Int)
    case needsManualCompOffConfirmation(targetTag: ShiftTag, manualCompOffMinutes: Int)
}

public struct DailyEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: String { dateKey }
    public var dateKey: String                // YYYY-MM-DD
    public var overtimeMinutes: Int           // 整数分钟（小时工模式下表示当日工作总分钟）
    public var rateType: OvertimeRateType
    public var shiftTag: ShiftTag
    public var compOffUsedMinutes: Int        // 当日请调休消耗的分钟数
    public var compOffUsedIsAutoFilled: Bool  // true 表示由点击「调休」班次自动填入，改回其他班次时自动撤销
    public var convertOvertimeToCompOff: Bool // true 表示当日加班手动选择转调休（不计加班费、不占月计薪上限）
    public var startTime: String?             // 可选 HH:MM
    public var endTime: String?               // 可选 HH:MM
    public var crossesMidnight: Bool
    public var breakMinutes: Int
    public var allowance: Double              // 当日津贴/餐补/夜班补
    public var deduction: Double              // 当日扣款
    public var note: String
    public var updatedAt: Date

    public init(
        dateKey: String,
        overtimeMinutes: Int = 0,
        rateType: OvertimeRateType = .weekday,
        shiftTag: ShiftTag = .normal,
        compOffUsedMinutes: Int = 0,
        compOffUsedIsAutoFilled: Bool = false,
        convertOvertimeToCompOff: Bool = false,
        startTime: String? = nil,
        endTime: String? = nil,
        crossesMidnight: Bool = false,
        breakMinutes: Int = 0,
        allowance: Double = 0,
        deduction: Double = 0,
        note: String = "",
        updatedAt: Date = Date()
    ) {
        self.dateKey = dateKey
        self.overtimeMinutes = max(0, overtimeMinutes)
        self.rateType = rateType
        self.shiftTag = shiftTag
        self.compOffUsedMinutes = max(0, compOffUsedMinutes)
        self.compOffUsedIsAutoFilled = self.compOffUsedMinutes > 0 ? compOffUsedIsAutoFilled : false
        self.convertOvertimeToCompOff = self.overtimeMinutes > 0 ? convertOvertimeToCompOff : false
        self.startTime = startTime
        self.endTime = endTime
        self.crossesMidnight = crossesMidnight
        self.breakMinutes = max(0, breakMinutes)
        self.allowance = max(0, allowance)
        self.deduction = max(0, deduction)
        self.note = note
        self.updatedAt = updatedAt
    }

    /// 兼容 v1.0 ~ v1.4.2 旧版 JSON 存档：旧记录缺少 compOffUsedIsAutoFilled 时一律视为手动录入，避免误删有效调休
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let dateKey = try c.decode(String.self, forKey: .dateKey)
        let overtimeMinutes = try c.decodeIfPresent(Int.self, forKey: .overtimeMinutes) ?? 0
        let rateType = try c.decodeIfPresent(OvertimeRateType.self, forKey: .rateType) ?? .weekday
        let shiftTag = try c.decodeIfPresent(ShiftTag.self, forKey: .shiftTag) ?? .normal
        let compOffUsedMinutes = try c.decodeIfPresent(Int.self, forKey: .compOffUsedMinutes) ?? 0
        let compOffUsedIsAutoFilled = try c.decodeIfPresent(Bool.self, forKey: .compOffUsedIsAutoFilled) ?? false
        let convertOvertimeToCompOff = try c.decodeIfPresent(Bool.self, forKey: .convertOvertimeToCompOff) ?? false
        let startTime = try c.decodeIfPresent(String.self, forKey: .startTime)
        let endTime = try c.decodeIfPresent(String.self, forKey: .endTime)
        let crossesMidnight = try c.decodeIfPresent(Bool.self, forKey: .crossesMidnight) ?? false
        let breakMinutes = try c.decodeIfPresent(Int.self, forKey: .breakMinutes) ?? 0
        let allowance = try c.decodeIfPresent(Double.self, forKey: .allowance) ?? 0
        let deduction = try c.decodeIfPresent(Double.self, forKey: .deduction) ?? 0
        let note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        let updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()

        self.init(
            dateKey: dateKey,
            overtimeMinutes: overtimeMinutes,
            rateType: rateType,
            shiftTag: shiftTag,
            compOffUsedMinutes: compOffUsedMinutes,
            compOffUsedIsAutoFilled: compOffUsedIsAutoFilled,
            convertOvertimeToCompOff: convertOvertimeToCompOff,
            startTime: startTime,
            endTime: endTime,
            crossesMidnight: crossesMidnight,
            breakMinutes: breakMinutes,
            allowance: allowance,
            deduction: deduction,
            note: note,
            updatedAt: updatedAt
        )
    }

    /// 切换班次标签时的纯领域状态流转：
    /// - 切到「调休」且当前调休扣减为 0 时，自动按每日标准工时填入并标记为系统自动填入；
    /// - 从「调休」切回其他班次时，若为系统自动填入则直接撤销扣减，若为用户手动填入则返回待确认结果防止误删。
    public func transitioningShiftTag(to newTag: ShiftTag, defaultCompOffMinutes: Int) -> ShiftTagChangeOutcome {
        guard newTag != shiftTag else {
            return .applied(entry: self, autoFilledCompOffMinutes: 0, clearedAutoCompOffMinutes: 0)
        }

        if newTag == .compOffUsed {
            var next = self
            next.shiftTag = .compOffUsed
            let autoMinutes = max(0, defaultCompOffMinutes)
            if next.compOffUsedMinutes == 0 && autoMinutes > 0 {
                next.compOffUsedMinutes = autoMinutes
                next.compOffUsedIsAutoFilled = true
                return .applied(entry: next, autoFilledCompOffMinutes: autoMinutes, clearedAutoCompOffMinutes: 0)
            }
            return .applied(entry: next, autoFilledCompOffMinutes: 0, clearedAutoCompOffMinutes: 0)
        }

        if shiftTag == .compOffUsed && compOffUsedMinutes > 0 {
            if compOffUsedIsAutoFilled {
                var next = self
                let cleared = next.compOffUsedMinutes
                next.shiftTag = newTag
                next.compOffUsedMinutes = 0
                next.compOffUsedIsAutoFilled = false
                return .applied(entry: next, autoFilledCompOffMinutes: 0, clearedAutoCompOffMinutes: cleared)
            } else {
                return .needsManualCompOffConfirmation(targetTag: newTag, manualCompOffMinutes: compOffUsedMinutes)
            }
        }

        var next = self
        next.shiftTag = newTag
        if next.compOffUsedMinutes == 0 {
            next.compOffUsedIsAutoFilled = false
        }
        return .applied(entry: next, autoFilledCompOffMinutes: 0, clearedAutoCompOffMinutes: 0)
    }

    /// 用户在确认弹窗中选择「保留」或「清空」手动调休时长后，应用最终班次切换结果
    public func resolvingManualCompOffShiftChange(to newTag: ShiftTag, keepManualCompOff: Bool) -> DailyEntry {
        var next = self
        next.shiftTag = newTag
        next.compOffUsedIsAutoFilled = false
        if !keepManualCompOff {
            next.compOffUsedMinutes = 0
        }
        return next
    }

    /// 更新当日详情（调休时长/补贴/扣款/备注）：
    /// 若用户修改了调休时长，则明确标记为手动录入；若仅修改备注/补贴/扣款而未改动调休时长，保留原有来源标记。
    public func updatingExtras(
        compOffUsedMinutes newCompOffMinutes: Int,
        allowance: Double,
        deduction: Double,
        note: String
    ) -> DailyEntry {
        let clampedCompOff = max(0, newCompOffMinutes)
        var next = self
        if clampedCompOff == 0 {
            next.compOffUsedMinutes = 0
            next.compOffUsedIsAutoFilled = false
        } else if clampedCompOff != self.compOffUsedMinutes {
            next.compOffUsedMinutes = clampedCompOff
            next.compOffUsedIsAutoFilled = false
        } else {
            next.compOffUsedMinutes = clampedCompOff
        }
        next.allowance = max(0, allowance)
        next.deduction = max(0, deduction)
        next.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return next
    }

    public var isEffectivelyEmpty: Bool {
        overtimeMinutes == 0
            && compOffUsedMinutes == 0
            && shiftTag == .normal
            && allowance == 0
            && deduction == 0
            && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var mode: AccountingMode
    public var cycleStartDay: Int                  // 1...28，1 代表自然月
    public var baseSalary: Double                  // 标准工时月底薪
    public var useCustomHourlyRate: Bool           // true 时直接使用 customHourlyRate
    public var customHourlyRate: Double            // 自定义时薪 / 小时工单价
    public var weekdayMultiplier: Double           // 默认 1.5
    public var weekendMultiplier: Double           // 默认 2.0
    public var holidayMultiplier: Double           // 默认 3.0
    public var hourlyModeUsesMultipliers: Bool     // 小时工模式是否叠加倍率
    public var hoursPerWorkday: Double             // 每日标准工时，默认 8.0
    public var monthlyHealthLimitHours: Double     // 默认 36.0
    public var monthlyPaidOvertimeCapHours: Double // 月度计薪加班上限（0 = 无上限；如 36 或 60，超出自动转调休不算钱）
    public var dailyPaidCutoffTime: String?        // 每日最晚计薪时间（如 "21:30"，nil = 不限；所有日期起止时间/打卡超过此时刻自动转调休）
    public var dailyWeekdayPaidCapHours: Double    // 平时单日计薪上限（小时，0 = 不限；如 3.0 对应 18:30~21:30，用于快捷选无起止时间时封顶）
    public var fixedMonthlyAllowance: Double       // 月固定补贴（全勤/房补等）
    public var fixedMonthlyDeduction: Double       // 月固定扣款（五险一金等）
    public var quickHourPresets: [Double]          // 3 秒快捷小时按钮
    public var showHoursInMenuBar: Bool            // 菜单栏图标旁直接展示本周期工时
    public var showMoneyOnCalendar: Bool           // 日历格显示金额
    public var showShiftBadgeOnCalendar: Bool      // 日历格显示班次角标
    public var showDesktopWidget: Bool             // 在桌面显示常驻毛玻璃小组件
    public var desktopWidgetSize: DesktopWidgetSize
    public var desktopWidgetAlwaysOnTop: Bool      // false=贴桌面壁纸层，true=置顶悬浮
    public var desktopWidgetLocked: Bool           // 锁定位置防止误拖
    public var desktopWidgetOpacity: Double        // 0.0（纯透明）~ 1.0（浓毛玻璃），默认 0.32 清透玻璃
    public var desktopWidgetX: Double?             // 记住上次桌面 X 坐标
    public var desktopWidgetY: Double?             // 记住上次桌面 Y 坐标
    public var autoAdvanceAfterQuickSelect: Bool   // 点选快捷工时后自动跳到下一天（连录模式）

    public static let `default` = AppSettings(
        mode: .standard,
        cycleStartDay: 1,
        baseSalary: 6000,
        useCustomHourlyRate: false,
        customHourlyRate: 30,
        weekdayMultiplier: 1.5,
        weekendMultiplier: 2.0,
        holidayMultiplier: 3.0,
        hourlyModeUsesMultipliers: false,
        hoursPerWorkday: 8.0,
        monthlyHealthLimitHours: 36.0,
        monthlyPaidOvertimeCapHours: 0.0,
        dailyPaidCutoffTime: nil,
        dailyWeekdayPaidCapHours: 0.0,
        fixedMonthlyAllowance: 0,
        fixedMonthlyDeduction: 0,
        quickHourPresets: [0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 8.0],
        showHoursInMenuBar: true,
        showMoneyOnCalendar: true,
        showShiftBadgeOnCalendar: true,
        showDesktopWidget: true,
        desktopWidgetSize: .medium,
        desktopWidgetAlwaysOnTop: false,
        desktopWidgetLocked: false,
        desktopWidgetOpacity: 0.32,
        desktopWidgetX: nil,
        desktopWidgetY: nil,
        autoAdvanceAfterQuickSelect: false
    )

    /// 标准化每日最晚计薪时间（允许 "21:30"、"21：30" 等格式，空或非法值返回 nil）
    public static func normalizedCutoffTime(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "：", with: ":")
        guard !cleaned.isEmpty else { return nil }
        let parts = cleaned.split(separator: ":")
        guard parts.count == 2,
              let h = Int(parts[0]),
              let m = Int(parts[1]),
              (0...23).contains(h),
              (0...59).contains(m)
        else { return nil }
        return String(format: "%02d:%02d", h, m)
    }

    public init(
        mode: AccountingMode,
        cycleStartDay: Int,
        baseSalary: Double,
        useCustomHourlyRate: Bool,
        customHourlyRate: Double,
        weekdayMultiplier: Double,
        weekendMultiplier: Double,
        holidayMultiplier: Double,
        hourlyModeUsesMultipliers: Bool,
        hoursPerWorkday: Double,
        monthlyHealthLimitHours: Double,
        monthlyPaidOvertimeCapHours: Double = 0.0,
        dailyPaidCutoffTime: String? = nil,
        dailyWeekdayPaidCapHours: Double = 0.0,
        fixedMonthlyAllowance: Double,
        fixedMonthlyDeduction: Double,
        quickHourPresets: [Double],
        showHoursInMenuBar: Bool,
        showMoneyOnCalendar: Bool,
        showShiftBadgeOnCalendar: Bool,
        showDesktopWidget: Bool = true,
        desktopWidgetSize: DesktopWidgetSize = .medium,
        desktopWidgetAlwaysOnTop: Bool = false,
        desktopWidgetLocked: Bool = false,
        desktopWidgetOpacity: Double = 0.32,
        desktopWidgetX: Double? = nil,
        desktopWidgetY: Double? = nil,
        autoAdvanceAfterQuickSelect: Bool = false
    ) {
        self.mode = mode
        self.cycleStartDay = min(28, max(1, cycleStartDay))
        self.baseSalary = max(0, baseSalary)
        self.useCustomHourlyRate = useCustomHourlyRate
        self.customHourlyRate = max(0, customHourlyRate)
        self.weekdayMultiplier = max(0.1, weekdayMultiplier)
        self.weekendMultiplier = max(0.1, weekendMultiplier)
        self.holidayMultiplier = max(0.1, holidayMultiplier)
        self.hourlyModeUsesMultipliers = hourlyModeUsesMultipliers
        self.hoursPerWorkday = min(24, max(1, hoursPerWorkday))
        self.monthlyHealthLimitHours = min(300, max(1, monthlyHealthLimitHours))
        self.monthlyPaidOvertimeCapHours = min(300, max(0, monthlyPaidOvertimeCapHours))
        self.dailyPaidCutoffTime = AppSettings.normalizedCutoffTime(dailyPaidCutoffTime)
        self.dailyWeekdayPaidCapHours = min(24, max(0, dailyWeekdayPaidCapHours))
        self.fixedMonthlyAllowance = max(0, fixedMonthlyAllowance)
        self.fixedMonthlyDeduction = max(0, fixedMonthlyDeduction)
        self.quickHourPresets = quickHourPresets.isEmpty ? [1.0, 2.0, 3.0] : quickHourPresets
        self.showHoursInMenuBar = showHoursInMenuBar
        self.showMoneyOnCalendar = showMoneyOnCalendar
        self.showShiftBadgeOnCalendar = showShiftBadgeOnCalendar
        self.showDesktopWidget = showDesktopWidget
        self.desktopWidgetSize = desktopWidgetSize
        self.desktopWidgetAlwaysOnTop = desktopWidgetAlwaysOnTop
        self.desktopWidgetLocked = desktopWidgetLocked
        self.desktopWidgetOpacity = min(1.0, max(0.0, desktopWidgetOpacity))
        self.desktopWidgetX = desktopWidgetX
        self.desktopWidgetY = desktopWidgetY
        self.autoAdvanceAfterQuickSelect = autoAdvanceAfterQuickSelect
    }

    /// 兼容旧版 v1.0 / v1.1 / v1.3 JSON 存档（缺失新增字段时自动采用默认值）
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings.default
        self.init(
            mode: try c.decodeIfPresent(AccountingMode.self, forKey: .mode) ?? d.mode,
            cycleStartDay: try c.decodeIfPresent(Int.self, forKey: .cycleStartDay) ?? d.cycleStartDay,
            baseSalary: try c.decodeIfPresent(Double.self, forKey: .baseSalary) ?? d.baseSalary,
            useCustomHourlyRate: try c.decodeIfPresent(Bool.self, forKey: .useCustomHourlyRate) ?? d.useCustomHourlyRate,
            customHourlyRate: try c.decodeIfPresent(Double.self, forKey: .customHourlyRate) ?? d.customHourlyRate,
            weekdayMultiplier: try c.decodeIfPresent(Double.self, forKey: .weekdayMultiplier) ?? d.weekdayMultiplier,
            weekendMultiplier: try c.decodeIfPresent(Double.self, forKey: .weekendMultiplier) ?? d.weekendMultiplier,
            holidayMultiplier: try c.decodeIfPresent(Double.self, forKey: .holidayMultiplier) ?? d.holidayMultiplier,
            hourlyModeUsesMultipliers: try c.decodeIfPresent(Bool.self, forKey: .hourlyModeUsesMultipliers) ?? d.hourlyModeUsesMultipliers,
            hoursPerWorkday: try c.decodeIfPresent(Double.self, forKey: .hoursPerWorkday) ?? d.hoursPerWorkday,
            monthlyHealthLimitHours: try c.decodeIfPresent(Double.self, forKey: .monthlyHealthLimitHours) ?? d.monthlyHealthLimitHours,
            monthlyPaidOvertimeCapHours: try c.decodeIfPresent(Double.self, forKey: .monthlyPaidOvertimeCapHours) ?? d.monthlyPaidOvertimeCapHours,
            dailyPaidCutoffTime: try c.decodeIfPresent(String.self, forKey: .dailyPaidCutoffTime),
            dailyWeekdayPaidCapHours: try c.decodeIfPresent(Double.self, forKey: .dailyWeekdayPaidCapHours) ?? d.dailyWeekdayPaidCapHours,
            fixedMonthlyAllowance: try c.decodeIfPresent(Double.self, forKey: .fixedMonthlyAllowance) ?? d.fixedMonthlyAllowance,
            fixedMonthlyDeduction: try c.decodeIfPresent(Double.self, forKey: .fixedMonthlyDeduction) ?? d.fixedMonthlyDeduction,
            quickHourPresets: try c.decodeIfPresent([Double].self, forKey: .quickHourPresets) ?? d.quickHourPresets,
            showHoursInMenuBar: try c.decodeIfPresent(Bool.self, forKey: .showHoursInMenuBar) ?? d.showHoursInMenuBar,
            showMoneyOnCalendar: try c.decodeIfPresent(Bool.self, forKey: .showMoneyOnCalendar) ?? d.showMoneyOnCalendar,
            showShiftBadgeOnCalendar: try c.decodeIfPresent(Bool.self, forKey: .showShiftBadgeOnCalendar) ?? d.showShiftBadgeOnCalendar,
            showDesktopWidget: try c.decodeIfPresent(Bool.self, forKey: .showDesktopWidget) ?? d.showDesktopWidget,
            desktopWidgetSize: try c.decodeIfPresent(DesktopWidgetSize.self, forKey: .desktopWidgetSize) ?? d.desktopWidgetSize,
            desktopWidgetAlwaysOnTop: try c.decodeIfPresent(Bool.self, forKey: .desktopWidgetAlwaysOnTop) ?? d.desktopWidgetAlwaysOnTop,
            desktopWidgetLocked: try c.decodeIfPresent(Bool.self, forKey: .desktopWidgetLocked) ?? d.desktopWidgetLocked,
            desktopWidgetOpacity: try c.decodeIfPresent(Double.self, forKey: .desktopWidgetOpacity) ?? d.desktopWidgetOpacity,
            desktopWidgetX: try c.decodeIfPresent(Double.self, forKey: .desktopWidgetX),
            desktopWidgetY: try c.decodeIfPresent(Double.self, forKey: .desktopWidgetY),
            autoAdvanceAfterQuickSelect: try c.decodeIfPresent(Bool.self, forKey: .autoAdvanceAfterQuickSelect) ?? d.autoAdvanceAfterQuickSelect
        )
    }

    public func multiplier(for rateType: OvertimeRateType) -> Double {
        switch rateType {
        case .weekday: return weekdayMultiplier
        case .weekend: return weekendMultiplier
        case .holiday: return holidayMultiplier
        }
    }

    /// 实际生效的基础小时单价（标准模式支持“底薪 ÷ 21.75 ÷ 每日工时”或自定义时薪）
    public var effectiveHourlyRate: Double {
        switch mode {
        case .hourly:
            return customHourlyRate
        case .standard:
            if useCustomHourlyRate {
                return customHourlyRate
            }
            guard hoursPerWorkday > 0 else { return 0 }
            return baseSalary / 21.75 / hoursPerWorkday
        case .compOff:
            return 0
        }
    }

    /// 跨端同步设置时，保留当前 Mac 的桌面小组件外观与菜单栏布局，仅同步共享的记账/算薪/日历配置
    public func mergingSharedFields(from remote: AppSettings) -> AppSettings {
        var copy = remote
        copy.showHoursInMenuBar = self.showHoursInMenuBar
        copy.showDesktopWidget = self.showDesktopWidget
        copy.desktopWidgetSize = self.desktopWidgetSize
        copy.desktopWidgetAlwaysOnTop = self.desktopWidgetAlwaysOnTop
        copy.desktopWidgetLocked = self.desktopWidgetLocked
        copy.desktopWidgetOpacity = self.desktopWidgetOpacity
        copy.desktopWidgetX = self.desktopWidgetX
        copy.desktopWidgetY = self.desktopWidgetY
        copy.autoAdvanceAfterQuickSelect = self.autoAdvanceAfterQuickSelect
        return copy
    }

    /// 判断共享记账/薪资/周期/倍率设置是否已偏离出厂默认值（忽略仅限 Mac 本机的小组件外观字段）
    public var hasCustomSharedSettings: Bool {
        AppSettings.default.mergingSharedFields(from: self) != AppSettings.default
    }

    public func toRateSnapshot(lockedAt: Date = Date()) -> CycleRateSnapshot {
        CycleRateSnapshot(
            mode: mode,
            baseSalary: baseSalary,
            useCustomHourlyRate: useCustomHourlyRate,
            customHourlyRate: customHourlyRate,
            weekdayMultiplier: weekdayMultiplier,
            weekendMultiplier: weekendMultiplier,
            holidayMultiplier: holidayMultiplier,
            hourlyModeUsesMultipliers: hourlyModeUsesMultipliers,
            hoursPerWorkday: hoursPerWorkday,
            monthlyPaidOvertimeCapHours: monthlyPaidOvertimeCapHours,
            dailyPaidCutoffTime: dailyPaidCutoffTime,
            dailyWeekdayPaidCapHours: dailyWeekdayPaidCapHours,
            fixedMonthlyAllowance: fixedMonthlyAllowance,
            fixedMonthlyDeduction: fixedMonthlyDeduction,
            lockedAt: lockedAt
        )
    }

    public func applyingRateSnapshot(_ snap: CycleRateSnapshot) -> AppSettings {
        var copy = self
        copy.mode = snap.mode
        copy.baseSalary = snap.baseSalary
        copy.useCustomHourlyRate = snap.useCustomHourlyRate
        copy.customHourlyRate = snap.customHourlyRate
        copy.weekdayMultiplier = snap.weekdayMultiplier
        copy.weekendMultiplier = snap.weekendMultiplier
        copy.holidayMultiplier = snap.holidayMultiplier
        copy.hourlyModeUsesMultipliers = snap.hourlyModeUsesMultipliers
        copy.hoursPerWorkday = snap.hoursPerWorkday
        copy.monthlyPaidOvertimeCapHours = snap.monthlyPaidOvertimeCapHours
        copy.dailyPaidCutoffTime = snap.dailyPaidCutoffTime
        copy.dailyWeekdayPaidCapHours = snap.dailyWeekdayPaidCapHours
        copy.fixedMonthlyAllowance = snap.fixedMonthlyAllowance
        copy.fixedMonthlyDeduction = snap.fixedMonthlyDeduction
        return copy
    }

    public func hasSameRateParameters(as other: AppSettings) -> Bool {
        mode == other.mode
            && abs(baseSalary - other.baseSalary) < 0.001
            && useCustomHourlyRate == other.useCustomHourlyRate
            && abs(customHourlyRate - other.customHourlyRate) < 0.001
            && abs(weekdayMultiplier - other.weekdayMultiplier) < 0.001
            && abs(weekendMultiplier - other.weekendMultiplier) < 0.001
            && abs(holidayMultiplier - other.holidayMultiplier) < 0.001
            && hourlyModeUsesMultipliers == other.hourlyModeUsesMultipliers
            && abs(hoursPerWorkday - other.hoursPerWorkday) < 0.001
            && abs(monthlyPaidOvertimeCapHours - other.monthlyPaidOvertimeCapHours) < 0.001
            && AppSettings.normalizedCutoffTime(dailyPaidCutoffTime) == AppSettings.normalizedCutoffTime(other.dailyPaidCutoffTime)
            && abs(dailyWeekdayPaidCapHours - other.dailyWeekdayPaidCapHours) < 0.001
            && abs(fixedMonthlyAllowance - other.fixedMonthlyAllowance) < 0.001
            && abs(fixedMonthlyDeduction - other.fixedMonthlyDeduction) < 0.001
    }
}

/// 历史考勤周期薪资与倍率快照（涨薪/改设置时自动锁定历史月份口径，防止篡改旧账单）
public struct CycleRateSnapshot: Codable, Equatable, Sendable {
    public var mode: AccountingMode
    public var baseSalary: Double
    public var useCustomHourlyRate: Bool
    public var customHourlyRate: Double
    public var weekdayMultiplier: Double
    public var weekendMultiplier: Double
    public var holidayMultiplier: Double
    public var hourlyModeUsesMultipliers: Bool
    public var hoursPerWorkday: Double
    public var monthlyPaidOvertimeCapHours: Double
    public var dailyPaidCutoffTime: String?
    public var dailyWeekdayPaidCapHours: Double
    public var fixedMonthlyAllowance: Double
    public var fixedMonthlyDeduction: Double
    public var lockedAt: Date

    public init(
        mode: AccountingMode,
        baseSalary: Double,
        useCustomHourlyRate: Bool,
        customHourlyRate: Double,
        weekdayMultiplier: Double,
        weekendMultiplier: Double,
        holidayMultiplier: Double,
        hourlyModeUsesMultipliers: Bool,
        hoursPerWorkday: Double,
        monthlyPaidOvertimeCapHours: Double = 0.0,
        dailyPaidCutoffTime: String? = nil,
        dailyWeekdayPaidCapHours: Double = 0.0,
        fixedMonthlyAllowance: Double,
        fixedMonthlyDeduction: Double,
        lockedAt: Date = Date()
    ) {
        self.mode = mode
        self.baseSalary = baseSalary
        self.useCustomHourlyRate = useCustomHourlyRate
        self.customHourlyRate = customHourlyRate
        self.weekdayMultiplier = weekdayMultiplier
        self.weekendMultiplier = weekendMultiplier
        self.holidayMultiplier = holidayMultiplier
        self.hourlyModeUsesMultipliers = hourlyModeUsesMultipliers
        self.hoursPerWorkday = hoursPerWorkday
        self.monthlyPaidOvertimeCapHours = min(300, max(0, monthlyPaidOvertimeCapHours))
        self.dailyPaidCutoffTime = AppSettings.normalizedCutoffTime(dailyPaidCutoffTime)
        self.dailyWeekdayPaidCapHours = min(24, max(0, dailyWeekdayPaidCapHours))
        self.fixedMonthlyAllowance = fixedMonthlyAllowance
        self.fixedMonthlyDeduction = fixedMonthlyDeduction
        self.lockedAt = lockedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings.default
        self.init(
            mode: try c.decodeIfPresent(AccountingMode.self, forKey: .mode) ?? d.mode,
            baseSalary: try c.decodeIfPresent(Double.self, forKey: .baseSalary) ?? d.baseSalary,
            useCustomHourlyRate: try c.decodeIfPresent(Bool.self, forKey: .useCustomHourlyRate) ?? d.useCustomHourlyRate,
            customHourlyRate: try c.decodeIfPresent(Double.self, forKey: .customHourlyRate) ?? d.customHourlyRate,
            weekdayMultiplier: try c.decodeIfPresent(Double.self, forKey: .weekdayMultiplier) ?? d.weekdayMultiplier,
            weekendMultiplier: try c.decodeIfPresent(Double.self, forKey: .weekendMultiplier) ?? d.weekendMultiplier,
            holidayMultiplier: try c.decodeIfPresent(Double.self, forKey: .holidayMultiplier) ?? d.holidayMultiplier,
            hourlyModeUsesMultipliers: try c.decodeIfPresent(Bool.self, forKey: .hourlyModeUsesMultipliers) ?? d.hourlyModeUsesMultipliers,
            hoursPerWorkday: try c.decodeIfPresent(Double.self, forKey: .hoursPerWorkday) ?? d.hoursPerWorkday,
            monthlyPaidOvertimeCapHours: try c.decodeIfPresent(Double.self, forKey: .monthlyPaidOvertimeCapHours) ?? 0.0,
            dailyPaidCutoffTime: try c.decodeIfPresent(String.self, forKey: .dailyPaidCutoffTime),
            dailyWeekdayPaidCapHours: try c.decodeIfPresent(Double.self, forKey: .dailyWeekdayPaidCapHours) ?? 0.0,
            fixedMonthlyAllowance: try c.decodeIfPresent(Double.self, forKey: .fixedMonthlyAllowance) ?? d.fixedMonthlyAllowance,
            fixedMonthlyDeduction: try c.decodeIfPresent(Double.self, forKey: .fixedMonthlyDeduction) ?? d.fixedMonthlyDeduction,
            lockedAt: try c.decodeIfPresent(Date.self, forKey: .lockedAt) ?? Date()
        )
    }
}

public struct ActiveTimer: Codable, Equatable, Sendable {
    public var startedAt: Date
    public var rateType: OvertimeRateType
    public var shiftTag: ShiftTag
    public var note: String

    public init(startedAt: Date, rateType: OvertimeRateType, shiftTag: ShiftTag = .normal, note: String = "") {
        self.startedAt = startedAt
        self.rateType = rateType
        self.shiftTag = shiftTag
        self.note = note
    }
}

public struct StoreSnapshot: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var exportedAt: Date
    public var settings: AppSettings
    public var settingsUpdatedAt: Date
    public var entries: [String: DailyEntry]                     // dateKey -> DailyEntry
    public var deletedEntryDates: [String: Date]                 // dateKey -> 删除墓碑时间戳
    public var cycleRateSnapshots: [String: CycleRateSnapshot]   // "YYYY-MM" -> 历史考勤周期锁定费率快照
    public var activeTimer: ActiveTimer?
    public var activeTimerUpdatedAt: Date

    public init(
        schemaVersion: Int = StoreSnapshot.currentSchemaVersion,
        exportedAt: Date = Date(),
        settings: AppSettings = .default,
        settingsUpdatedAt: Date = .distantPast,
        entries: [String: DailyEntry] = [:],
        deletedEntryDates: [String: Date] = [:],
        cycleRateSnapshots: [String: CycleRateSnapshot] = [:],
        activeTimer: ActiveTimer? = nil,
        activeTimerUpdatedAt: Date = .distantPast
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.settings = settings
        self.settingsUpdatedAt = settingsUpdatedAt
        self.entries = entries
        self.deletedEntryDates = deletedEntryDates
        self.cycleRateSnapshots = cycleRateSnapshots
        self.activeTimer = activeTimer
        self.activeTimerUpdatedAt = activeTimerUpdatedAt
    }

    /// 向后兼容 v1.0 ~ v1.3 旧版 store.json
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? StoreSnapshot.currentSchemaVersion
        self.exportedAt = try c.decodeIfPresent(Date.self, forKey: .exportedAt) ?? Date()
        self.settings = try c.decodeIfPresent(AppSettings.self, forKey: .settings) ?? .default
        self.settingsUpdatedAt = try c.decodeIfPresent(Date.self, forKey: .settingsUpdatedAt) ?? .distantPast
        self.entries = try c.decodeIfPresent([String: DailyEntry].self, forKey: .entries) ?? [:]
        self.deletedEntryDates = try c.decodeIfPresent([String: Date].self, forKey: .deletedEntryDates) ?? [:]
        self.cycleRateSnapshots = try c.decodeIfPresent([String: CycleRateSnapshot].self, forKey: .cycleRateSnapshots) ?? [:]
        self.activeTimer = try c.decodeIfPresent(ActiveTimer.self, forKey: .activeTimer)
        self.activeTimerUpdatedAt = try c.decodeIfPresent(Date.self, forKey: .activeTimerUpdatedAt) ?? .distantPast
    }
}

public struct PayCycleRange: Equatable, Sendable {
    public let anchorYear: Int
    public let anchorMonth: Int
    public let startDate: Date
    public let endDate: Date
    public let startKey: String
    public let endKey: String
    public let isNaturalMonth: Bool

    public var cycleKey: String {
        String(format: "%04d-%02d", anchorYear, anchorMonth)
    }

    public var shortSpanText: String {
        "\(startKey.dropFirst(5)) ~ \(endKey.dropFirst(5))"
    }

    public var title: String {
        "\(anchorYear)年\(anchorMonth)月"
    }

    public var subtitle: String {
        if isNaturalMonth {
            return "自然月（1日 – 月底）"
        }
        return "考勤周期 \(startKey.dropFirst(5)) 至 \(endKey.dropFirst(5))"
    }
}

public struct EntryPayAllocation: Equatable, Sendable {
    public let dateKey: String
    public let totalOvertimeMinutes: Int
    public let paidMinutes: Int
    public let manualCompOffMinutes: Int
    public let dailyCutoffCompOffMinutes: Int
    public let overflowCompOffMinutes: Int
    public let pay: Double

    public init(
        dateKey: String,
        totalOvertimeMinutes: Int,
        paidMinutes: Int,
        manualCompOffMinutes: Int,
        dailyCutoffCompOffMinutes: Int = 0,
        overflowCompOffMinutes: Int,
        pay: Double
    ) {
        self.dateKey = dateKey
        self.totalOvertimeMinutes = totalOvertimeMinutes
        self.paidMinutes = paidMinutes
        self.manualCompOffMinutes = manualCompOffMinutes
        self.dailyCutoffCompOffMinutes = dailyCutoffCompOffMinutes
        self.overflowCompOffMinutes = overflowCompOffMinutes
        self.pay = pay
    }

    public var compOffEarnedMinutes: Int {
        manualCompOffMinutes + dailyCutoffCompOffMinutes + overflowCompOffMinutes
    }

    public var isFullyConvertedToCompOff: Bool {
        totalOvertimeMinutes > 0 && paidMinutes == 0
    }

    public var isPartiallyConvertedToCompOff: Bool {
        paidMinutes > 0 && compOffEarnedMinutes > 0
    }
}

public struct CycleSummary: Equatable, Sendable {
    public let cycle: PayCycleRange
    public let totalOvertimeMinutes: Int
    public let paidOvertimeMinutes: Int
    public let manualCompOffEarnedMinutes: Int
    public let dailyCutoffCompOffEarnedMinutes: Int
    public let overflowCompOffEarnedMinutes: Int
    public let paidCapHours: Double
    public let weekdayMinutes: Int
    public let weekendMinutes: Int
    public let holidayMinutes: Int
    public let recordedDaysCount: Int
    public let leaveDaysCount: Int
    public let weightedHours: Double
    public let overtimePay: Double
    public let dailyAllowanceTotal: Double
    public let dailyDeductionTotal: Double
    public let estimatedTotalPay: Double
    public let cycleCompOffEarnedMinutes: Int
    public let cycleCompOffUsedMinutes: Int
    public let allTimeRemainingCompOffMinutes: Int
    public let healthUsageRatio: Double
    public let healthLevel: HealthLevel
    public let isRateLocked: Bool
    public let effectiveBaseSalary: Double
    public let entryAllocations: [String: EntryPayAllocation]

    public init(
        cycle: PayCycleRange,
        totalOvertimeMinutes: Int,
        paidOvertimeMinutes: Int? = nil,
        manualCompOffEarnedMinutes: Int = 0,
        dailyCutoffCompOffEarnedMinutes: Int = 0,
        overflowCompOffEarnedMinutes: Int = 0,
        paidCapHours: Double = 0,
        weekdayMinutes: Int,
        weekendMinutes: Int,
        holidayMinutes: Int,
        recordedDaysCount: Int,
        leaveDaysCount: Int,
        weightedHours: Double,
        overtimePay: Double,
        dailyAllowanceTotal: Double,
        dailyDeductionTotal: Double,
        estimatedTotalPay: Double,
        cycleCompOffEarnedMinutes: Int,
        cycleCompOffUsedMinutes: Int,
        allTimeRemainingCompOffMinutes: Int,
        healthUsageRatio: Double,
        healthLevel: HealthLevel,
        isRateLocked: Bool = false,
        effectiveBaseSalary: Double = 0,
        entryAllocations: [String: EntryPayAllocation] = [:]
    ) {
        self.cycle = cycle
        self.totalOvertimeMinutes = totalOvertimeMinutes
        self.paidOvertimeMinutes = paidOvertimeMinutes ?? totalOvertimeMinutes
        self.manualCompOffEarnedMinutes = manualCompOffEarnedMinutes
        self.dailyCutoffCompOffEarnedMinutes = dailyCutoffCompOffEarnedMinutes
        self.overflowCompOffEarnedMinutes = overflowCompOffEarnedMinutes
        self.paidCapHours = paidCapHours
        self.weekdayMinutes = weekdayMinutes
        self.weekendMinutes = weekendMinutes
        self.holidayMinutes = holidayMinutes
        self.recordedDaysCount = recordedDaysCount
        self.leaveDaysCount = leaveDaysCount
        self.weightedHours = weightedHours
        self.overtimePay = overtimePay
        self.dailyAllowanceTotal = dailyAllowanceTotal
        self.dailyDeductionTotal = dailyDeductionTotal
        self.estimatedTotalPay = estimatedTotalPay
        self.cycleCompOffEarnedMinutes = cycleCompOffEarnedMinutes
        self.cycleCompOffUsedMinutes = cycleCompOffUsedMinutes
        self.allTimeRemainingCompOffMinutes = allTimeRemainingCompOffMinutes
        self.healthUsageRatio = healthUsageRatio
        self.healthLevel = healthLevel
        self.isRateLocked = isRateLocked
        self.effectiveBaseSalary = effectiveBaseSalary
        self.entryAllocations = entryAllocations
    }

    public var totalOvertimeHours: Double {
        OvertimeCalculator.round2(Double(totalOvertimeMinutes) / 60.0)
    }

    public var paidCapMinutes: Int {
        paidCapHours > 0 ? Int((paidCapHours * 60.0).rounded()) : 0
    }
}

public struct CycleTrendPoint: Equatable, Sendable, Identifiable {
    public var id: String { cycleKey }
    public let cycleKey: String
    public let anchorYear: Int
    public let anchorMonth: Int
    public let shortLabel: String
    public let totalMinutes: Int
    public let overtimePay: Double
    public let recordedDays: Int

    public init(
        cycleKey: String,
        anchorYear: Int,
        anchorMonth: Int,
        shortLabel: String,
        totalMinutes: Int,
        overtimePay: Double,
        recordedDays: Int
    ) {
        self.cycleKey = cycleKey
        self.anchorYear = anchorYear
        self.anchorMonth = anchorMonth
        self.shortLabel = shortLabel
        self.totalMinutes = totalMinutes
        self.overtimePay = overtimePay
        self.recordedDays = recordedDays
    }
}

public struct YearSummary: Equatable, Sendable {
    public let year: Int
    public let totalMinutes: Int
    public let weekdayMinutes: Int
    public let weekendMinutes: Int
    public let holidayMinutes: Int
    public let recordedDaysCount: Int
    public let totalOvertimePay: Double
    public let activeMonthsCount: Int

    public var averageMonthlyHours: Double {
        guard activeMonthsCount > 0 else { return 0 }
        return OvertimeCalculator.round2(Double(totalMinutes) / 60.0 / Double(activeMonthsCount))
    }
}
