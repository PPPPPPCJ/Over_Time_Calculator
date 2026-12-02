import Foundation

public enum SpecialDayKind: String, Codable, Equatable, Sendable {
    /// 法定节假日（《劳动法》第44条：300% 法定节假日加班倍率）
    case statutoryHoliday
    /// 节假日连休/调休休息日（按休息日 200% 倍率计，除非另行调休）
    case holidayRest
    /// 周末调休补班日（原周六/周日被调为正常工作日，加班按平时 150% 倍率计）
    case makeupWorkday
}

public struct SpecialDayInfo: Codable, Equatable, Sendable {
    public let dateKey: String
    public let kind: SpecialDayKind
    public let name: String

    public init(dateKey: String, kind: SpecialDayKind, name: String) {
        self.dateKey = dateKey
        self.kind = kind
        self.name = name
    }

    /// 日历格子上展示的精简标签
    public var shortBadge: String {
        switch kind {
        case .statutoryHoliday:
            return name
        case .holidayRest:
            return "休"
        case .makeupWorkday:
            return "班"
        }
    }

    /// 对应的默认推荐加班倍率类型
    public var recommendedRateType: OvertimeRateType {
        switch kind {
        case .statutoryHoliday:
            return .holiday
        case .holidayRest:
            return .weekend
        case .makeupWorkday:
            return .weekday
        }
    }
}

/// 内置国务院办公厅 2025–2027 年法定节假日与调休补班表（零网络依赖开箱即用，严格区分 3 倍法定日、连休休息日与周末补班日）
public enum HolidayCalendar {
    public static func info(forDateKey key: String) -> SpecialDayInfo? {
        builtInSchedule[key]
    }

    private static let builtInSchedule: [String: SpecialDayInfo] = {
        var map: [String: SpecialDayInfo] = [:]

        func add(_ keys: [String], kind: SpecialDayKind, name: String) {
            for k in keys {
                map[k] = SpecialDayInfo(dateKey: k, kind: kind, name: name)
            }
        }

        // ==================== 2025 年（国办发明电〔2024〕12号）====================
        // 1. 元旦：1月1日放假1天
        add(["2025-01-01"], kind: .statutoryHoliday, name: "元旦")

        // 2. 春节：1月28日（除夕）~2月4日放假调休8天；1月26日（周日）、2月8日（周六）上班
        add(["2025-01-28", "2025-01-29", "2025-01-30", "2025-01-31"], kind: .statutoryHoliday, name: "春节")
        add(["2025-02-01", "2025-02-02", "2025-02-03", "2025-02-04"], kind: .holidayRest, name: "春节休")
        add(["2025-01-26", "2025-02-08"], kind: .makeupWorkday, name: "补班")

        // 3. 清明节：4月4日~4月6日放假3天
        add(["2025-04-04"], kind: .statutoryHoliday, name: "清明")
        add(["2025-04-05", "2025-04-06"], kind: .holidayRest, name: "清明休")

        // 4. 劳动节：5月1日~5月5日放假调休5天；4月27日（周日）上班
        add(["2025-05-01", "2025-05-02"], kind: .statutoryHoliday, name: "五一")
        add(["2025-05-03", "2025-05-04", "2025-05-05"], kind: .holidayRest, name: "五一休")
        add(["2025-04-27"], kind: .makeupWorkday, name: "补班")

        // 5. 端午节：5月31日~6月2日放假3天
        add(["2025-05-31"], kind: .statutoryHoliday, name: "端午")
        add(["2025-06-01", "2025-06-02"], kind: .holidayRest, name: "端午休")

        // 6. 国庆节 + 中秋节：10月1日~10月8日放假调休8天；9月28日（周日）、10月11日（周六）上班
        add(["2025-10-01", "2025-10-02", "2025-10-03"], kind: .statutoryHoliday, name: "国庆")
        add(["2025-10-06"], kind: .statutoryHoliday, name: "中秋")
        add(["2025-10-04", "2025-10-05", "2025-10-07", "2025-10-08"], kind: .holidayRest, name: "国庆休")
        add(["2025-09-28", "2025-10-11"], kind: .makeupWorkday, name: "补班")

        // ==================== 2026 年（国办发明电〔2025〕7号）====================
        // 1. 元旦：1月1日~1月3日放假调休3天；1月4日（周日）上班
        add(["2026-01-01"], kind: .statutoryHoliday, name: "元旦")
        add(["2026-01-02", "2026-01-03"], kind: .holidayRest, name: "元旦休")
        add(["2026-01-04"], kind: .makeupWorkday, name: "补班")

        // 2. 春节：2月15日（腊月廿八）~2月23日（初七）放假调休9天（2月16日除夕~2月19日初三为法定4天）；2月14日（周六）、2月28日（周六）上班
        add(["2026-02-15"], kind: .holidayRest, name: "春节休")
        add(["2026-02-16", "2026-02-17", "2026-02-18", "2026-02-19"], kind: .statutoryHoliday, name: "春节")
        add(["2026-02-20", "2026-02-21", "2026-02-22", "2026-02-23"], kind: .holidayRest, name: "春节休")
        add(["2026-02-14", "2026-02-28"], kind: .makeupWorkday, name: "补班")

        // 3. 清明节：4月4日~4月6日放假3天（4月5日清明节）
        add(["2026-04-04", "2026-04-06"], kind: .holidayRest, name: "清明休")
        add(["2026-04-05"], kind: .statutoryHoliday, name: "清明")

        // 4. 劳动节：5月1日~5月5日放假调休5天；5月9日（周六）上班
        add(["2026-05-01", "2026-05-02"], kind: .statutoryHoliday, name: "五一")
        add(["2026-05-03", "2026-05-04", "2026-05-05"], kind: .holidayRest, name: "五一休")
        add(["2026-05-09"], kind: .makeupWorkday, name: "补班")

        // 5. 端午节：6月19日~6月21日放假3天
        add(["2026-06-19"], kind: .statutoryHoliday, name: "端午")
        add(["2026-06-20", "2026-06-21"], kind: .holidayRest, name: "端午休")

        // 6. 中秋节：9月25日~9月27日放假3天
        add(["2026-09-25"], kind: .statutoryHoliday, name: "中秋")
        add(["2026-09-26", "2026-09-27"], kind: .holidayRest, name: "中秋休")

        // 7. 国庆节：10月1日~10月7日放假调休7天；9月20日（周日）、10月10日（周六）上班
        add(["2026-10-01", "2026-10-02", "2026-10-03"], kind: .statutoryHoliday, name: "国庆")
        add(["2026-10-04", "2026-10-05", "2026-10-06", "2026-10-07"], kind: .holidayRest, name: "国庆休")
        add(["2026-09-20", "2026-10-10"], kind: .makeupWorkday, name: "补班")

        // ==================== 2027 年（国务院办公厅 2027 节假日通知）====================
        // 1. 元旦：1月1日~1月3日放假3天
        add(["2027-01-01"], kind: .statutoryHoliday, name: "元旦")
        add(["2027-01-02", "2027-01-03"], kind: .holidayRest, name: "元旦休")

        // 2. 春节：2月5日（除夕）~2月13日放假调休9天；1月31日（周日）、2月14日（周日）上班
        add(["2027-02-05", "2027-02-06", "2027-02-07", "2027-02-08"], kind: .statutoryHoliday, name: "春节")
        add(["2027-02-09", "2027-02-10", "2027-02-11", "2027-02-12", "2027-02-13"], kind: .holidayRest, name: "春节休")
        add(["2027-01-31", "2027-02-14"], kind: .makeupWorkday, name: "补班")

        // 3. 清明节：4月3日~4月5日放假3天（4月5日清明）
        add(["2027-04-03", "2027-04-04"], kind: .holidayRest, name: "清明休")
        add(["2027-04-05"], kind: .statutoryHoliday, name: "清明")

        // 4. 劳动节：5月1日~5月5日放假调休5天；5月8日（周六）上班
        add(["2027-05-01", "2027-05-02"], kind: .statutoryHoliday, name: "五一")
        add(["2027-05-03", "2027-05-04", "2027-05-05"], kind: .holidayRest, name: "五一休")
        add(["2027-05-08"], kind: .makeupWorkday, name: "补班")

        // 5. 端午节：6月9日放假1天
        add(["2027-06-09"], kind: .statutoryHoliday, name: "端午")

        // 6. 中秋节：9月15日放假1天
        add(["2027-09-15"], kind: .statutoryHoliday, name: "中秋")

        // 7. 国庆节：10月1日~10月7日放假调休7天；9月26日（周日）、10月9日（周六）上班
        add(["2027-10-01", "2027-10-02", "2027-10-03"], kind: .statutoryHoliday, name: "国庆")
        add(["2027-10-04", "2027-10-05", "2027-10-06", "2027-10-07"], kind: .holidayRest, name: "国庆休")
        add(["2027-09-26", "2027-10-09"], kind: .makeupWorkday, name: "补班")

        return map
    }()
}
