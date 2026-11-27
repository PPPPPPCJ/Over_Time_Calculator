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

public struct DailyEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: String { dateKey }
    public var dateKey: String                // YYYY-MM-DD
    public var overtimeMinutes: Int           // 整数分钟（小时工模式下表示当日工作总分钟）
    public var rateType: OvertimeRateType
    public var shiftTag: ShiftTag
    public var compOffUsedMinutes: Int        // 当日请调休消耗的分钟数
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
        self.startTime = startTime
        self.endTime = endTime
        self.crossesMidnight = crossesMidnight
        self.breakMinutes = max(0, breakMinutes)
        self.allowance = max(0, allowance)
        self.deduction = max(0, deduction)
        self.note = note
        self.updatedAt = updatedAt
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
        desktopWidgetY: nil
    )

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
        desktopWidgetY: Double? = nil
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
    }

    /// 兼容旧版 v1.0 / v1.1 JSON 存档（缺失新增小组件字段时自动采用默认值）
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
            desktopWidgetY: try c.decodeIfPresent(Double.self, forKey: .desktopWidgetY)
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
    public var entries: [String: DailyEntry]   // dateKey -> DailyEntry
    public var activeTimer: ActiveTimer?

    public init(
        schemaVersion: Int = StoreSnapshot.currentSchemaVersion,
        exportedAt: Date = Date(),
        settings: AppSettings = .default,
        entries: [String: DailyEntry] = [:],
        activeTimer: ActiveTimer? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.settings = settings
        self.entries = entries
        self.activeTimer = activeTimer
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

public struct CycleSummary: Equatable, Sendable {
    public let cycle: PayCycleRange
    public let totalOvertimeMinutes: Int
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

    public var totalOvertimeHours: Double {
        OvertimeCalculator.round2(Double(totalOvertimeMinutes) / 60.0)
    }
}
