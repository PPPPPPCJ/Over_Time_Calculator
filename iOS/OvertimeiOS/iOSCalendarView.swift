import OvertimeCore
import SwiftUI

struct iOSCalendarView: View {
    @Bindable var vm: iOSViewModel

    private let weekdayTitles = ["一", "二", "三", "四", "五", "六", "日"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 7)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    cycleHeaderStrip
                    summaryCard
                    liveTimerCard
                    calendarCard
                    iOSQuickDayEditor(vm: vm)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .background(Color(.systemGroupedBackground))
            .refreshable {
                await vm.syncNow(silent: false)
            }
            .navigationTitle("安心记加班")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("今天") {
                        vm.jumpToToday()
                    }
                    .font(.system(size: 14, weight: .semibold))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if vm.syncConfig.enabled && vm.syncConfig.isConfigured {
                            Task { await vm.syncNow(silent: false) }
                        } else {
                            vm.selectedTab = .settings
                        }
                    } label: {
                        if vm.isSyncing {
                            ProgressView()
                        } else if vm.syncConfig.enabled && vm.syncConfig.isConfigured {
                            Image(systemName: vm.lastSyncError != nil ? "exclamationmark.icloud" : "checkmark.icloud")
                                .foregroundStyle(vm.lastSyncError != nil ? .orange : .blue)
                        } else {
                            Image(systemName: "icloud.slash")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private var cycleHeaderStrip: some View {
        HStack {
            Button {
                vm.shiftCycle(by: -1)
            } label: {
                Image(systemName: "chevron.left.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.secondary.opacity(0.65))
            }

            Spacer()

            VStack(spacing: 1) {
                Text(vm.currentCycle.title)
                    .font(.system(size: 17, weight: .bold))
                Text(vm.currentCycle.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                vm.shiftCycle(by: 1)
            } label: {
                Image(systemName: "chevron.right.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.secondary.opacity(0.65))
            }
        }
        .padding(.horizontal, 4)
    }

    private var summaryCard: some View {
        let s = vm.cycleSummary
        let cfg = vm.effectiveCycleSettings

        return VStack(spacing: 10) {
            if vm.isCurrentCycleRateLocked {
                HStack {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.teal)
                    let capSuffix = s.paidCapMinutes > 0 ? " · 上限 \(OvertimeCalculator.formatHours(s.paidCapMinutes))h" : ""
                    Text("已锁当期历史费率（底薪 ¥\(OvertimeCalculator.formatMoney(cfg.baseSalary))\(capSuffix)）")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.teal)
                        .lineLimit(1)
                    Spacer()
                    Button("按新费率重算") {
                        vm.unlockCurrentCycleRate()
                    }
                    .font(.system(size: 11.5, weight: .semibold))
                }
            }

            HStack(alignment: .firstTextBaseline) {
                switch cfg.mode {
                case .standard:
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本周期预计到手（\(cfg.mode.shortTitle)）")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("¥\(OvertimeCalculator.formatMoney(s.estimatedTotalPay))")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    Spacer()
                    HStack(spacing: 14) {
                        metricView(title: "加班工时", value: "\(OvertimeCalculator.formatHours(s.totalOvertimeMinutes))h", tint: .blue)
                        metricView(title: "加班费", value: "¥\(OvertimeCalculator.formatMoney(s.overtimePay))", tint: .orange)
                    }

                case .hourly:
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本周期预估总收入（\(cfg.mode.shortTitle)）")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("¥\(OvertimeCalculator.formatMoney(s.estimatedTotalPay))")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    Spacer()
                    HStack(spacing: 14) {
                        metricView(title: "总工时", value: "\(OvertimeCalculator.formatHours(s.totalOvertimeMinutes))h", tint: .blue)
                        metricView(title: "时薪", value: "¥\(OvertimeCalculator.formatMoney(cfg.effectiveHourlyRate))", tint: .green)
                    }

                case .compOff:
                    let remainDays = Double(s.allTimeRemainingCompOffMinutes) / (cfg.hoursPerWorkday * 60.0)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("累计剩余可调休")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.2f 天", remainDays))
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(remainDays >= 0 ? .green : .red)
                    }
                    Spacer()
                    HStack(spacing: 14) {
                        metricView(title: "本周期加班", value: "\(OvertimeCalculator.formatHours(s.totalOvertimeMinutes))h", tint: .blue)
                        metricView(title: "本周期已休", value: "\(OvertimeCalculator.formatHours(s.cycleCompOffUsedMinutes))h", tint: .purple)
                    }
                }
            }

            if cfg.mode != .compOff && s.paidCapMinutes > 0 {
                let denom = max(Double(s.paidCapMinutes), Double(s.paidOvertimeMinutes + s.cycleCompOffEarnedMinutes), 1.0)
                let paidFrac = min(1.0, max(0.0, Double(s.paidOvertimeMinutes) / denom))
                let compFrac = min(1.0 - paidFrac, max(0.0, Double(s.cycleCompOffEarnedMinutes) / denom))

                VStack(spacing: 5) {
                    HStack(spacing: 4) {
                        Text("平时 \(OvertimeCalculator.formatHours(s.weekdayMinutes))h · 周末 \(OvertimeCalculator.formatHours(s.weekendMinutes))h · 节日 \(OvertimeCalculator.formatHours(s.holidayMinutes))h")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        HStack(spacing: 4) {
                            Text("计薪 \(OvertimeCalculator.formatHours(s.paidOvertimeMinutes))/\(OvertimeCalculator.formatHours(s.paidCapMinutes))h")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(s.paidOvertimeMinutes >= s.paidCapMinutes ? Color.orange : Color.blue)
                            if s.cycleCompOffEarnedMinutes > 0 {
                                Text("· 转+\(OvertimeCalculator.formatHours(s.cycleCompOffEarnedMinutes))h")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.purple)
                            }
                        }
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.16))
                            HStack(spacing: s.paidOvertimeMinutes > 0 && s.cycleCompOffEarnedMinutes > 0 ? 1.5 : 0) {
                                if paidFrac > 0 {
                                    Rectangle()
                                        .fill(Color.blue)
                                        .frame(width: geo.size.width * paidFrac)
                                }
                                if compFrac > 0 {
                                    Rectangle()
                                        .fill(Color.purple)
                                        .frame(width: geo.size.width * compFrac)
                                }
                            }
                            .clipShape(Capsule())
                        }
                    }
                    .frame(height: 6)
                }
            } else {
                VStack(spacing: 5) {
                    HStack(spacing: 4) {
                        Text("平时 \(OvertimeCalculator.formatHours(s.weekdayMinutes))h · 周末 \(OvertimeCalculator.formatHours(s.weekendMinutes))h · 节日 \(OvertimeCalculator.formatHours(s.holidayMinutes))h")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        if s.cycleCompOffUsedMinutes > 0 && cfg.mode != .compOff {
                            Text("· 调休-\(OvertimeCalculator.formatHours(s.cycleCompOffUsedMinutes))h")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.purple)
                        }
                        Spacer()
                        let pct = Int((s.healthUsageRatio * 100).rounded())
                        Text("\(pct)% / \(Int(cfg.monthlyHealthLimitHours))h")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(healthColor(s.healthLevel))
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.16))
                            Capsule()
                                .fill(healthColor(s.healthLevel))
                                .frame(width: geo.size.width * min(1.0, max(0.0, s.healthUsageRatio)))
                        }
                    }
                    .frame(height: 6)
                }
            }

            if cfg.mode != .compOff && (s.paidCapMinutes > 0 || cfg.dailyPaidCutoffTime != nil || cfg.dailyWeekdayPaidCapHours > 0 || s.cycleCompOffEarnedMinutes > 0 || s.cycleCompOffUsedMinutes > 0 || s.allTimeRemainingCompOffMinutes != 0) {
                let remainMin = s.allTimeRemainingCompOffMinutes
                let remainDays = Double(remainMin) / (cfg.hoursPerWorkday * 60.0)
                HStack(spacing: 5) {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.purple)
                    Text("转调 +\(OvertimeCalculator.formatHours(s.cycleCompOffEarnedMinutes))h · 已休 -\(OvertimeCalculator.formatHours(s.cycleCompOffUsedMinutes))h")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.purple)
                        .lineLimit(1)
                    Spacer()
                    Text("可调休 \(OvertimeCalculator.formatHours(remainMin))h (\(String(format: "%.2f", remainDays))天)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(remainMin >= 0 ? Color.purple : Color.red)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.purple.opacity(0.09))
                )
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private var liveTimerCard: some View {
        HStack(spacing: 10) {
            if let timer = vm.activeTimer {
                Circle().fill(Color.green).frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 1) {
                    Text("加班计时中 · 始于 \(OvertimeCalculator.formatClockTime(from: timer.startedAt))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.green)
                    Text(vm.elapsedTimerString)
                        .font(.system(size: 18, weight: .bold, design: .monospaced))
                }
                Spacer()
                Button("结束保存") {
                    vm.stopAndSaveLiveTimer()
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .controlSize(.small)

                Button("放弃") {
                    vm.cancelLiveTimer()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                Image(systemName: "timer")
                    .font(.system(size: 16))
                    .foregroundStyle(.blue)
                Text("实时加班打卡（双端自动同步）")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("开始计时") {
                    vm.startLiveTimer()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(vm.activeTimer != nil ? Color.green.opacity(0.12) : Color(.secondarySystemGroupedBackground))
        )
    }

    private var calendarCard: some View {
        VStack(spacing: 8) {
            LazyVGrid(columns: columns, spacing: 5) {
                ForEach(Array(weekdayTitles.enumerated()), id: \.offset) { idx, label in
                    Text(label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(idx >= 5 ? Color.orange : Color.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: columns, spacing: 5) {
                let allocations = vm.cycleSummary.entryAllocations
                ForEach(Array(vm.gridDays.enumerated()), id: \.offset) { _, dateOpt in
                    if let date = dateOpt {
                        let key = DateKeyHelper.dateKey(from: date)
                        iOSDayCell(
                            date: date,
                            dateKey: key,
                            entry: vm.entries[key],
                            allocation: allocations[key],
                            settings: vm.effectiveCycleSettings,
                            isToday: key == vm.todayKey,
                            isSelected: key == vm.selectedDateKey,
                            showMonthPrefix: !vm.currentCycle.isNaturalMonth && DateKeyHelper.gregorian.component(.day, from: date) == 1
                        )
                        .onTapGesture {
                            vm.selectDate(date)
                        }
                    } else {
                        Color.clear.frame(height: 54)
                    }
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func metricView(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(title).font(.system(size: 10.5)).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
        }
    }

    private func healthColor(_ level: HealthLevel) -> Color {
        switch level {
        case .normal: return .blue
        case .warning: return .orange
        case .exceeded: return .red
        }
    }
}

private struct iOSDayCell: View {
    let date: Date
    let dateKey: String
    let entry: DailyEntry?
    let allocation: EntryPayAllocation?
    let settings: AppSettings
    let isToday: Bool
    let isSelected: Bool
    let showMonthPrefix: Bool

    var body: some View {
        let dayNum = DateKeyHelper.gregorian.component(.day, from: date)
        let monthNum = DateKeyHelper.gregorian.component(.month, from: date)
        let special = HolidayCalendar.info(forDateKey: dateKey)
        let isRestHighlight: Bool = {
            if let special { return special.kind != .makeupWorkday }
            return DateKeyHelper.isNaturalWeekend(date)
        }()

        VStack(spacing: 2) {
            HStack(spacing: 1.5) {
                Text(showMonthPrefix ? "\(monthNum)/1" : "\(dayNum)")
                    .font(.system(size: 11.5, weight: isToday || isSelected ? .bold : .medium))
                    .foregroundStyle(isToday ? .white : (isRestHighlight ? Color.orange : Color.primary))
                    .padding(.horizontal, isToday ? 4.5 : 0)
                    .padding(.vertical, isToday ? 1 : 0)
                    .background(isToday ? Capsule().fill(Color.blue) : nil)

                if let note = entry?.note, !note.isEmpty {
                    Circle().fill(Color.orange.opacity(0.85)).frame(width: 4, height: 4)
                }

                Spacer(minLength: 0)

                if let e = entry, e.compOffUsedMinutes > 0, e.overtimeMinutes > 0 {
                    Text("调\(OvertimeCalculator.formatHours(e.compOffUsedMinutes))h")
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 0.5)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Color.purple))
                        .lineLimit(1)
                } else if settings.showShiftBadgeOnCalendar, let badge = entry?.shiftTag.badgeText {
                    Text(badge)
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 0.5)
                        .background(RoundedRectangle(cornerRadius: 3).fill(shiftColor(entry!.shiftTag)))
                } else if let e = entry, e.compOffUsedMinutes > 0 {
                    Text("调")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 0.5)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Color.purple))
                } else if let special {
                    Text(special.shortBadge)
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(specialColor(special.kind))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            if let e = entry, e.overtimeMinutes > 0 {
                let isFullCompOff = settings.mode != .compOff && (allocation?.isFullyConvertedToCompOff ?? e.convertOvertimeToCompOff)
                let isPartialCompOff = settings.mode != .compOff && (allocation?.isPartiallyConvertedToCompOff ?? false)

                Text("+\(OvertimeCalculator.formatHours(e.overtimeMinutes))h")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isFullCompOff ? Color.purple : rateColor(e.rateType))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                if settings.mode != .compOff {
                    if isFullCompOff {
                        Text("转调休")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.purple)
                            .lineLimit(1)
                    } else if isPartialCompOff, let alloc = allocation {
                        Text(settings.showMoneyOnCalendar ? "¥\(Int(alloc.pay.rounded()))·调" : "含转调")
                            .font(.system(size: 8.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(.purple)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    } else if settings.showMoneyOnCalendar {
                        let pay = allocation?.pay ?? OvertimeCalculator.payForEntry(e, settings: settings)
                        if pay > 0 {
                            Text("¥\(Int(pay.rounded()))")
                                .font(.system(size: 9))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                }
            } else if let e = entry, e.compOffUsedMinutes > 0 {
                Text("休\(OvertimeCalculator.formatHours(e.compOffUsedMinutes))h")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.purple)
                    .lineLimit(1)
            } else {
                Text(" ").font(.system(size: 10))
            }
        }
        .padding(4)
        .frame(maxWidth: .infinity)
        .frame(height: 54)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(cellBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(isSelected ? Color.blue : Color.primary.opacity(0.05), lineWidth: isSelected ? 1.8 : 0.7)
                )
        )
    }

    private var cellBackground: Color {
        if isSelected { return Color.blue.opacity(0.13) }
        if let e = entry, e.overtimeMinutes > 0 {
            if settings.mode != .compOff && (allocation?.isFullyConvertedToCompOff ?? e.convertOvertimeToCompOff) {
                return Color.purple.opacity(0.09)
            }
            return rateColor(e.rateType).opacity(0.08)
        }
        if let e = entry, e.compOffUsedMinutes > 0 { return Color.purple.opacity(0.09) }
        return Color(.tertiarySystemGroupedBackground).opacity(0.6)
    }

    private func rateColor(_ type: OvertimeRateType) -> Color {
        switch type {
        case .weekday: return .blue
        case .weekend: return .orange
        case .holiday: return .red
        }
    }

    private func shiftColor(_ tag: ShiftTag) -> Color {
        switch tag {
        case .normal: return .gray
        case .dayShift: return .teal
        case .nightShift: return .indigo
        case .leave: return .pink
        case .compOffUsed: return .purple
        case .rest: return .gray
        }
    }

    private func specialColor(_ kind: SpecialDayKind) -> Color {
        switch kind {
        case .statutoryHoliday: return .red
        case .holidayRest: return .orange
        case .makeupWorkday: return .indigo
        }
    }
}

// MARK: - 3 秒快捷记加班面板（iPhone 触控优化）

private struct iOSQuickDayEditor: View {
    @Bindable var vm: iOSViewModel

    @State private var inputMode: Int = 0
    @State private var startTimeStr: String = "19:00"
    @State private var endTimeStr: String = "21:30"
    @State private var breakMinutesStr: String = "0"

    @State private var showMoreDetails: Bool = false
    @State private var compOffUsedStr: String = "0"
    @State private var allowanceStr: String = "0"
    @State private var deductionStr: String = "0"
    @State private var noteStr: String = ""

    private let presetColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        let entry = vm.selectedEntry
        let eff = vm.effectiveCycleSettings
        let alloc = vm.cycleSummary.entryAllocations[entry.dateKey]
        let dateObj = DateKeyHelper.date(fromKey: vm.selectedDateKey) ?? Date()
        let special = HolidayCalendar.info(forDateKey: vm.selectedDateKey)
        let specialSuffix = special.map { " · \($0.name)" } ?? ""
        let dayHeader = "\(vm.selectedDateKey.dropFirst(5)) \(DateKeyHelper.weekdayChineseLabel(for: dateObj))\(specialSuffix)"

        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(dayHeader)
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                if inputMode == 0 {
                    Button {
                        vm.toggleAutoAdvance()
                    } label: {
                        Text(vm.settings.autoAdvanceAfterQuickSelect ? "连录下一天 ✓" : "连录下一天")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(vm.settings.autoAdvanceAfterQuickSelect ? .white : .primary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(vm.settings.autoAdvanceAfterQuickSelect ? Color.teal : Color(.tertiarySystemFill)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                if !entry.isEffectivelyEmpty {
                    Button(role: .destructive) {
                        vm.clearSelectedDay()
                    } label: {
                        Label("清空", systemImage: "trash")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            Picker("倍率", selection: Binding(
                get: { entry.rateType },
                set: { vm.setRateType($0) }
            )) {
                ForEach(OvertimeRateType.allCases) { rt in
                    Text("\(rt.shortLabel) \(String(format: "%.1fx", eff.multiplier(for: rt)))").tag(rt)
                }
            }
            .pickerStyle(.segmented)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(ShiftTag.allCases) { tag in
                        let active = entry.shiftTag == tag
                        Button {
                            vm.setShiftTag(tag)
                        } label: {
                            Text(tag.label)
                                .font(.system(size: 12.5, weight: active ? .bold : .medium))
                                .foregroundStyle(active ? .white : .primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(active ? Color.blue : Color(.tertiarySystemFill)))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack {
                Text(eff.mode == .hourly ? "当日工时：" : "加班时长：")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("\(OvertimeCalculator.formatHours(entry.overtimeMinutes)) 小时")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.blue)
                if eff.mode != .compOff && entry.overtimeMinutes > 0 {
                    let pay = alloc?.pay ?? OvertimeCalculator.payForEntry(entry, settings: eff)
                    if alloc?.isFullyConvertedToCompOff == true || entry.convertOvertimeToCompOff {
                        let label: String = {
                            if entry.convertOvertimeToCompOff { return "· 手动转调 ¥0" }
                            if let a = alloc, a.dailyCutoffCompOffMinutes > 0 && a.overflowCompOffMinutes == 0 {
                                return "· \(eff.dailyPaidCutoffTime ?? "21:30")后转调 ¥0"
                            }
                            return "· 超额转调 ¥0"
                        }()
                        Text(label)
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(.purple)
                    } else if let a = alloc, a.isPartiallyConvertedToCompOff {
                        Text("· ¥\(OvertimeCalculator.formatMoney(pay))")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.orange)
                        Text("· 转+\(OvertimeCalculator.formatHours(a.compOffEarnedMinutes))h")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.purple)
                    } else {
                        Text("· ¥\(OvertimeCalculator.formatMoney(pay))")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.orange)
                    }
                }
                if entry.compOffUsedMinutes > 0 {
                    Text("· 调休-\(OvertimeCalculator.formatHours(entry.compOffUsedMinutes))h")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.purple)
                }
                Spacer()
                Picker("", selection: $inputMode) {
                    Text("快捷选").tag(0)
                    Text("起止时间").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 128)
            }

            if inputMode == 0 {
                LazyVGrid(columns: presetColumns, spacing: 8) {
                    ForEach(vm.settings.quickHourPresets, id: \.self) { preset in
                        let presetMin = Int((preset * 60.0).rounded())
                        let isSelected = entry.overtimeMinutes == presetMin && presetMin > 0
                        Button {
                            vm.setQuickHours(preset)
                        } label: {
                            Text("\(OvertimeCalculator.formatHours(presetMin))h")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(isSelected ? .white : .primary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(isSelected ? Color.blue : Color(.tertiarySystemFill))
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 8) {
                    Button("-0.5h") { vm.adjustMinutes(by: -30) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button("+0.5h") { vm.adjustMinutes(by: 30) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button("+15m") { vm.adjustMinutes(by: 15) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Spacer()
                    Button("清零") { vm.setQuickHours(0) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            } else {
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("开始 (HH:MM)").font(.system(size: 11)).foregroundStyle(.secondary)
                            TextField("19:00", text: $startTimeStr)
                                .textFieldStyle(.roundedBorder)
                                .keyboardType(.numbersAndPunctuation)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("结束 (早于开始=次日)").font(.system(size: 11)).foregroundStyle(.secondary)
                            TextField("21:30", text: $endTimeStr)
                                .textFieldStyle(.roundedBorder)
                                .keyboardType(.numbersAndPunctuation)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("休(分)").font(.system(size: 11)).foregroundStyle(.secondary)
                            TextField("0", text: $breakMinutesStr)
                                .textFieldStyle(.roundedBorder)
                                .keyboardType(.numberPad)
                                .frame(width: 60)
                        }
                    }
                    Button {
                        vm.applyTimeRange(
                            start: startTimeStr,
                            end: endTimeStr,
                            breakMinutes: Int(breakMinutesStr) ?? 0
                        )
                    } label: {
                        Text("应用起止时间").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            if eff.mode != .compOff && entry.overtimeMinutes > 0 {
                let hasAutoComp = (alloc?.dailyCutoffCompOffMinutes ?? 0) > 0 || (alloc?.overflowCompOffMinutes ?? 0) > 0
                let isClockCutoff = entry.startTime != nil && entry.endTime != nil && eff.dailyPaidCutoffTime != nil
                let cutoffTag = isClockCutoff
                    ? "\(eff.dailyPaidCutoffTime!)后"
                    : "超单日\(OvertimeCalculator.formatHours(Int((eff.dailyWeekdayPaidCapHours * 60).rounded())))h"

                HStack(spacing: 8) {
                    Image(systemName: entry.convertOvertimeToCompOff ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.triangle.2.circlepath")
                        .font(.system(size: 13))
                        .foregroundStyle(entry.convertOvertimeToCompOff || hasAutoComp ? Color.purple : Color.secondary)
                    if entry.convertOvertimeToCompOff {
                        Text("已手动转调休（¥0，不占计薪上限）")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.purple)
                            .lineLimit(1)
                    } else if let a = alloc, a.dailyCutoffCompOffMinutes > 0 && a.overflowCompOffMinutes > 0 {
                        Text("\(cutoffTag)转 \(OvertimeCalculator.formatHours(a.dailyCutoffCompOffMinutes))h + 月超转 \(OvertimeCalculator.formatHours(a.overflowCompOffMinutes))h")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.purple)
                            .lineLimit(1)
                    } else if let a = alloc, a.dailyCutoffCompOffMinutes > 0 {
                        if a.paidMinutes > 0 {
                            Text("\(cutoffTag)转调：计薪 \(OvertimeCalculator.formatHours(a.paidMinutes))h · 转调 \(OvertimeCalculator.formatHours(a.dailyCutoffCompOffMinutes))h")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.purple)
                                .lineLimit(1)
                        } else {
                            Text("全段在\(cutoffTag)，当日 \(OvertimeCalculator.formatHours(a.dailyCutoffCompOffMinutes))h 自动转调")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.purple)
                                .lineLimit(1)
                        }
                    } else if let a = alloc, a.overflowCompOffMinutes > 0 {
                        if a.paidMinutes > 0 {
                            Text("超上限：计薪 \(OvertimeCalculator.formatHours(a.paidMinutes))h · 转调 \(OvertimeCalculator.formatHours(a.overflowCompOffMinutes))h")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.purple)
                                .lineLimit(1)
                        } else {
                            Text("已达月计薪上限，当日 \(OvertimeCalculator.formatHours(a.overflowCompOffMinutes))h 自动转调")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.purple)
                                .lineLimit(1)
                        }
                    } else {
                        Text("不计加班费？可将当天加班直接转为调休")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button {
                        vm.toggleSelectedConvertToCompOff()
                    } label: {
                        Text(entry.convertOvertimeToCompOff ? "已转调休 ✓" : "转为调休")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(entry.convertOvertimeToCompOff ? .white : .purple)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(entry.convertOvertimeToCompOff ? Color.purple : Color.purple.opacity(0.14)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(entry.convertOvertimeToCompOff || hasAutoComp ? Color.purple.opacity(0.09) : Color(.tertiarySystemGroupedBackground))
                )
            }

            DisclosureGroup(extrasHeaderTitle(for: entry), isExpanded: $showMoreDetails) {
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("请调休(h)").font(.system(size: 11)).foregroundStyle(.secondary)
                            TextField("0", text: $compOffUsedStr)
                                .textFieldStyle(.roundedBorder)
                                .keyboardType(.decimalPad)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("补贴(¥)").font(.system(size: 11)).foregroundStyle(.secondary)
                            TextField("0", text: $allowanceStr)
                                .textFieldStyle(.roundedBorder)
                                .keyboardType(.decimalPad)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("扣款(¥)").font(.system(size: 11)).foregroundStyle(.secondary)
                            TextField("0", text: $deductionStr)
                                .textFieldStyle(.roundedBorder)
                                .keyboardType(.decimalPad)
                        }
                    }
                    TextField("备注（如：项目发版 / 夜班餐补）", text: $noteStr)
                        .textFieldStyle(.roundedBorder)
                    Button {
                        vm.updateExtras(
                            compOffUsedHours: Double(compOffUsedStr) ?? 0,
                            allowance: Double(allowanceStr) ?? 0,
                            deduction: Double(deductionStr) ?? 0,
                            note: noteStr
                        )
                    } label: {
                        Text("保存当日详情").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.top, 8)
            }
            .font(.system(size: 13, weight: .medium))
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .onAppear { syncFields(from: vm.selectedEntry) }
        .onChange(of: vm.selectedDateKey) { _, _ in
            syncFields(from: vm.selectedEntry)
        }
        .onChange(of: vm.selectedEntry) { _, updated in
            syncFields(from: updated)
        }
        .alert(
            "保留已填的 \(OvertimeCalculator.formatHours(vm.pendingCompOffShiftPrompt?.manualCompOffMinutes ?? 0))h 调休扣减吗？",
            isPresented: Binding(
                get: { vm.pendingCompOffShiftPrompt != nil },
                set: { isPresented in
                    if !isPresented {
                        vm.cancelPendingCompOffShiftPrompt()
                    }
                }
            ),
            presenting: vm.pendingCompOffShiftPrompt
        ) { prompt in
            Button("保留 \(OvertimeCalculator.formatHours(prompt.manualCompOffMinutes))h 调休") {
                vm.resolvePendingCompOffShiftPrompt(prompt, keepManualCompOff: true)
            }
            Button("一并清空调休", role: .destructive) {
                vm.resolvePendingCompOffShiftPrompt(prompt, keepManualCompOff: false)
            }
            Button("取消", role: .cancel) {
                vm.cancelPendingCompOffShiftPrompt()
            }
        } message: { prompt in
            Text("该日期的 \(OvertimeCalculator.formatHours(prompt.manualCompOffMinutes)) 小时调休为手动填写。将班次改为「\(prompt.targetTag.label)」时，是否保留这笔调休扣减？")
        }
    }

    private func syncFields(from entry: DailyEntry) {
        startTimeStr = entry.startTime ?? "19:00"
        endTimeStr = entry.endTime ?? "21:30"
        breakMinutesStr = "\(entry.breakMinutes)"
        compOffUsedStr = entry.compOffUsedMinutes > 0 ? OvertimeCalculator.formatHours(entry.compOffUsedMinutes) : "0"
        allowanceStr = entry.allowance > 0 ? OvertimeCalculator.formatMoney(entry.allowance) : "0"
        deductionStr = entry.deduction > 0 ? OvertimeCalculator.formatMoney(entry.deduction) : "0"
        noteStr = entry.note
    }

    private func extrasHeaderTitle(for entry: DailyEntry) -> String {
        var tags: [String] = []
        if entry.compOffUsedMinutes > 0 {
            tags.append("调休\(OvertimeCalculator.formatHours(entry.compOffUsedMinutes))h")
        }
        if entry.allowance > 0 {
            tags.append("补¥\(OvertimeCalculator.formatMoney(entry.allowance))")
        }
        if entry.deduction > 0 {
            tags.append("扣¥\(OvertimeCalculator.formatMoney(entry.deduction))")
        }
        if !entry.note.isEmpty {
            tags.append(entry.note)
        }
        return tags.isEmpty ? "备注 / 补贴扣款 / 请调休" : "备注与调休：\(tags.joined(separator: " · "))"
    }
}
