import AppKit
import OvertimeCore
import SwiftUI

struct RootPopoverView: View {
    @Bindable var vm: AppViewModel
    let isStandaloneWindow: Bool

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                headerBar
                Divider()

                Group {
                    switch vm.activeTab {
                    case .calendar:
                        CalendarDashboardView(vm: vm)
                    case .stats:
                        StatsDashboardView(vm: vm)
                    case .batch:
                        BatchEntryView(vm: vm)
                    case .settings:
                        SettingsPanelView(vm: vm)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if let toast = vm.toastMessage {
                Text(toast)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        Capsule()
                            .fill(vm.toastIsError ? Color.red.opacity(0.92) : Color.primary.opacity(0.86))
                    )
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                    .padding(.bottom, 12)
                    .allowsHitTesting(false)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.18), value: vm.toastMessage)
        .frame(
            minWidth: 420,
            idealWidth: 432,
            maxWidth: isStandaloneWindow ? 560 : 440,
            minHeight: 620,
            idealHeight: 676,
            maxHeight: isStandaloneWindow ? 860 : 720
        )
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            vm.ensureDesktopWidgetAttached()
            vm.refreshLaunchAtLoginStatus()
            vm.refreshCurrentDayIfNeeded()
            vm.syncIfStale(minIntervalSeconds: 30)
            if !isStandaloneWindow {
                NSApplication.shared.activate()
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            // 周期切换
            HStack(spacing: 4) {
                Button {
                    vm.shiftCycle(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)

                VStack(alignment: .leading, spacing: 0) {
                    Text(vm.currentCycle.title)
                        .font(.system(size: 14, weight: .bold))
                    Text(vm.currentCycle.subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .frame(minWidth: 88, alignment: .leading)

                Button {
                    vm.shiftCycle(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)

                Button("今") {
                    vm.jumpToToday()
                }
                .font(.system(size: 11, weight: .semibold))
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("回到今天")
            }

            Spacer()

            // 顶部功能切换
            Picker("", selection: $vm.activeTab) {
                ForEach(PopoverTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 178)

            if vm.syncConfig.enabled && vm.syncConfig.isConfigured {
                Button {
                    Task { await vm.syncNow(silent: false) }
                } label: {
                    Image(systemName: vm.isSyncing
                          ? "arrow.triangle.2.circlepath"
                          : (vm.lastSyncError != nil ? "exclamationmark.icloud" : "checkmark.icloud"))
                        .font(.system(size: 13.5))
                        .foregroundStyle(vm.lastSyncError != nil ? Color.orange : Color.blue)
                }
                .buttonStyle(.borderless)
                .disabled(vm.isSyncing)
                .help(vm.isSyncing ? "正在与私有云同步..." : "立即与 iPhone 双向同步")
            }

            Button {
                vm.updateDesktopWidgetPreferences(visible: !vm.settings.showDesktopWidget)
            } label: {
                Image(systemName: vm.settings.showDesktopWidget ? "rectangle.on.rectangle.circle.fill" : "rectangle.on.rectangle.circle")
                    .font(.system(size: 14))
                    .foregroundStyle(vm.settings.showDesktopWidget ? Color.blue : Color.secondary)
            }
            .buttonStyle(.borderless)
            .help(vm.settings.showDesktopWidget ? "隐藏桌面小组件" : "在桌面显示小组件")

            if !isStandaloneWindow {
                Button {
                    vm.openMainWindow()
                } label: {
                    Image(systemName: "macwindow.badge.plus")
                        .font(.system(size: 13))
                }
                .buttonStyle(.borderless)
                .help("在桌面独立窗口中打开")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}

struct CalendarDashboardView: View {
    @Bindable var vm: AppViewModel

    private let weekdayTitles = ["一", "二", "三", "四", "五", "六", "日"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                summaryBanner
                liveTimerStrip
                calendarCard
                QuickDayEditorView(vm: vm)
            }
            .padding(12)
        }
    }

    // MARK: - Summary Card (Adapts to Mode)

    private var summaryBanner: some View {
        let s = vm.cycleSummary
        let cfg = vm.effectiveCycleSettings

        return VStack(spacing: 8) {
            if vm.isCurrentCycleRateLocked {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.teal)
                    let capSuffix = s.paidCapMinutes > 0 ? " · 上限 \(OvertimeCalculator.formatHours(s.paidCapMinutes))h" : ""
                    Text("已锁定当期历史费率（底薪 ¥\(OvertimeCalculator.formatMoney(cfg.baseSalary))\(capSuffix)）")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.teal)
                        .lineLimit(1)
                    Spacer()
                    Button("按新费率重算") {
                        vm.unlockCurrentCycleRate()
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 10.5))
                }
            }

            HStack(alignment: .firstTextBaseline) {
                switch cfg.mode {
                case .standard:
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本周期预计到手（\(cfg.mode.shortTitle)）")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("¥\(OvertimeCalculator.formatMoney(s.estimatedTotalPay))")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    }
                    Spacer()
                    HStack(spacing: 14) {
                        metricItem(
                            title: "加班工时",
                            value: "\(OvertimeCalculator.formatHours(s.totalOvertimeMinutes))h",
                            tint: .blue
                        )
                        metricItem(
                            title: "加班费",
                            value: "¥\(OvertimeCalculator.formatMoney(s.overtimePay))",
                            tint: .orange
                        )
                    }

                case .hourly:
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本周期预估总收入（\(cfg.mode.shortTitle)）")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("¥\(OvertimeCalculator.formatMoney(s.estimatedTotalPay))")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    Spacer()
                    HStack(spacing: 14) {
                        metricItem(
                            title: "总工时",
                            value: "\(OvertimeCalculator.formatHours(s.totalOvertimeMinutes))h",
                            tint: .blue
                        )
                        metricItem(
                            title: "时薪",
                            value: "¥\(OvertimeCalculator.formatMoney(cfg.effectiveHourlyRate))",
                            tint: .green
                        )
                    }

                case .compOff:
                    let remainDays = Double(s.allTimeRemainingCompOffMinutes) / (cfg.hoursPerWorkday * 60.0)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("累计剩余可调休（\(String(format: "%.1f", cfg.hoursPerWorkday))h/天）")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.2f 天", remainDays))
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(remainDays >= 0 ? Color.green : Color.red)
                    }
                    Spacer()
                    HStack(spacing: 14) {
                        metricItem(
                            title: "本周期加班",
                            value: "\(OvertimeCalculator.formatHours(s.totalOvertimeMinutes))h",
                            tint: .blue
                        )
                        metricItem(
                            title: "本周期已休",
                            value: "\(OvertimeCalculator.formatHours(s.cycleCompOffUsedMinutes))h",
                            tint: .purple
                        )
                    }
                }
            }

            // 计薪上限双色进度条 / 健康参考进度条 + 分类统计
            if cfg.mode != .compOff && s.paidCapMinutes > 0 {
                let denom = max(Double(s.paidCapMinutes), Double(s.paidOvertimeMinutes + s.cycleCompOffEarnedMinutes), 1.0)
                let paidFrac = min(1.0, max(0.0, Double(s.paidOvertimeMinutes) / denom))
                let compFrac = min(1.0 - paidFrac, max(0.0, Double(s.cycleCompOffEarnedMinutes) / denom))

                VStack(spacing: 5) {
                    HStack(spacing: 4) {
                        Text("平时 \(OvertimeCalculator.formatHours(s.weekdayMinutes))h · 周末 \(OvertimeCalculator.formatHours(s.weekendMinutes))h · 节日 \(OvertimeCalculator.formatHours(s.holidayMinutes))h")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        HStack(spacing: 4) {
                            Text("计薪 \(OvertimeCalculator.formatHours(s.paidOvertimeMinutes))/\(OvertimeCalculator.formatHours(s.paidCapMinutes))h")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(s.paidOvertimeMinutes >= s.paidCapMinutes ? Color.orange : Color.blue)
                            if s.cycleCompOffEarnedMinutes > 0 {
                                Text("· 转调+\(OvertimeCalculator.formatHours(s.cycleCompOffEarnedMinutes))h")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(.purple)
                            }
                        }
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.secondary.opacity(0.16))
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
                VStack(spacing: 4) {
                    HStack(spacing: 4) {
                        Text("平时 \(OvertimeCalculator.formatHours(s.weekdayMinutes))h · 周末 \(OvertimeCalculator.formatHours(s.weekendMinutes))h · 节日 \(OvertimeCalculator.formatHours(s.holidayMinutes))h")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        if s.cycleCompOffUsedMinutes > 0 && cfg.mode != .compOff {
                            Text("· 调休 -\(OvertimeCalculator.formatHours(s.cycleCompOffUsedMinutes))h")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.purple)
                        }
                        Spacer()
                        let pct = Int((s.healthUsageRatio * 100).rounded())
                        Text("\(pct)% / \(Int(cfg.monthlyHealthLimitHours))h")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(healthColor(s.healthLevel))
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.secondary.opacity(0.16))
                            Capsule()
                                .fill(healthColor(s.healthLevel))
                                .frame(width: geo.size.width * min(1.0, max(0.0, s.healthUsageRatio)))
                        }
                    }
                    .frame(height: 5)
                }
            }

            // 调休账户明细条（当启用月上限、单日截止规则、存在转调休、存在已休或累计有余额时展示）
            if cfg.mode != .compOff && (s.paidCapMinutes > 0 || cfg.dailyPaidCutoffTime != nil || cfg.dailyWeekdayPaidCapHours > 0 || s.cycleCompOffEarnedMinutes > 0 || s.cycleCompOffUsedMinutes > 0 || s.allTimeRemainingCompOffMinutes != 0) {
                let remainMin = s.allTimeRemainingCompOffMinutes
                let remainDays = Double(remainMin) / (cfg.hoursPerWorkday * 60.0)
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.purple)
                    Text("本期转调 +\(OvertimeCalculator.formatHours(s.cycleCompOffEarnedMinutes))h")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.purple)
                    Text("·")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Text("已休 -\(OvertimeCalculator.formatHours(s.cycleCompOffUsedMinutes))h")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("可调休 \(OvertimeCalculator.formatHours(remainMin))h (\(String(format: "%.2f", remainDays))天)")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(remainMin >= 0 ? Color.purple : Color.red)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Color.purple.opacity(0.08))
                )
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 11)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 11)
                        .stroke(Color.primary.opacity(0.07), lineWidth: 1)
                )
        )
    }

    private func metricItem(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .rounded))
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

    // MARK: - Live Timer Strip

    private var liveTimerStrip: some View {
        HStack(spacing: 8) {
            if let timer = vm.activeTimer {
                Circle()
                    .fill(Color.green)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 0) {
                    Text("加班计时中 · 始于 \(OvertimeCalculator.formatClockTime(from: timer.startedAt))")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.green)
                    Text(vm.elapsedTimerString)
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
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
                    .font(.system(size: 13))
                    .foregroundStyle(.blue)
                Text("实时加班打卡（自动同步到顶部菜单栏）")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("开始计时") {
                    vm.startLiveTimer()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(vm.activeTimer != nil ? Color.green.opacity(0.1) : Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(vm.activeTimer != nil ? Color.green.opacity(0.35) : Color.primary.opacity(0.06), lineWidth: 1)
                )
        )
    }

    // MARK: - Month Calendar Grid

    private var calendarCard: some View {
        VStack(spacing: 6) {
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(Array(weekdayTitles.enumerated()), id: \.offset) { idx, label in
                    Text(label)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(idx >= 5 ? Color.orange : Color.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: columns, spacing: 4) {
                let allocations = vm.cycleSummary.entryAllocations
                ForEach(Array(vm.gridDays.enumerated()), id: \.offset) { _, dateOpt in
                    if let date = dateOpt {
                        let key = DateKeyHelper.dateKey(from: date)
                        let entry = vm.entries[key]
                        Button {
                            vm.selectDate(date)
                        } label: {
                            CalendarDayCell(
                                date: date,
                                dateKey: key,
                                entry: entry,
                                allocation: allocations[key],
                                settings: vm.effectiveCycleSettings,
                                isToday: key == vm.todayKey,
                                isSelected: key == vm.selectedDateKey,
                                showMonthPrefix: !vm.currentCycle.isNaturalMonth && DateKeyHelper.gregorian.component(.day, from: date) == 1
                            )
                        }
                        .buttonStyle(.plain)
                    } else {
                        Color.clear
                            .frame(height: 50)
                    }
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 11)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 11)
                        .stroke(Color.primary.opacity(0.07), lineWidth: 1)
                )
        )
    }
}

struct CalendarDayCell: View {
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
            if let special {
                return special.kind != .makeupWorkday
            }
            return DateKeyHelper.isNaturalWeekend(date)
        }()

        VStack(spacing: 2) {
            HStack(spacing: 2) {
                Text(showMonthPrefix ? "\(monthNum)/1" : "\(dayNum)")
                    .font(.system(size: 11, weight: isToday || isSelected ? .bold : .medium))
                    .foregroundStyle(
                        isToday ? .white : (isRestHighlight ? Color.orange : Color.primary)
                    )
                    .padding(.horizontal, isToday ? 5 : 0)
                    .padding(.vertical, isToday ? 1 : 0)
                    .background(isToday ? Capsule().fill(Color.blue) : nil)

                if let note = entry?.note, !note.isEmpty {
                    Circle()
                        .fill(Color.orange.opacity(0.85))
                        .frame(width: 4, height: 4)
                }

                Spacer(minLength: 0)

                if let e = entry, e.compOffUsedMinutes > 0, e.overtimeMinutes > 0 {
                    // 同一天既有加班又有请调休（如上午调休 3.5h、晚上加班 3h）：右上角醒目展示「调3.5h」
                    Text("调\(OvertimeCalculator.formatHours(e.compOffUsedMinutes))h")
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 3.5)
                        .padding(.vertical, 0.5)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Color.purple))
                        .lineLimit(1)
                } else if settings.showShiftBadgeOnCalendar,
                          let badge = entry?.shiftTag.badgeText {
                    Text(badge)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 3.5)
                        .padding(.vertical, 0.5)
                        .background(RoundedRectangle(cornerRadius: 3).fill(shiftColor(entry!.shiftTag)))
                } else if let e = entry, e.compOffUsedMinutes > 0 {
                    Text("调")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 3.5)
                        .padding(.vertical, 0.5)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Color.purple))
                } else if let special {
                    Text(special.shortBadge)
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(specialBadgeColor(special.kind))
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
                    .minimumScaleFactor(0.8)

                if settings.mode != .compOff {
                    if isFullCompOff {
                        Text("转调休")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.purple)
                            .lineLimit(1)
                    } else if isPartialCompOff, let alloc = allocation {
                        Text(settings.showMoneyOnCalendar ? "¥\(OvertimeCalculator.formatMoney(alloc.pay))·调" : "含转调")
                            .font(.system(size: 8.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(.purple)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    } else if settings.showMoneyOnCalendar {
                        let pay = allocation?.pay ?? OvertimeCalculator.payForEntry(e, settings: settings)
                        if pay > 0 {
                            Text("¥\(OvertimeCalculator.formatMoney(pay))")
                                .font(.system(size: 9, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                }
            } else if let e = entry, e.compOffUsedMinutes > 0 {
                Text("休\(OvertimeCalculator.formatHours(e.compOffUsedMinutes))h")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.purple)
                    .lineLimit(1)
            } else {
                Text(" ")
                    .font(.system(size: 10))
            }
        }
        .padding(4)
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(cellBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(
                            isSelected ? Color.blue : Color.primary.opacity(0.05),
                            lineWidth: isSelected ? 1.8 : 0.8
                        )
                )
        )
        .contentShape(Rectangle())
    }

    private var cellBackground: Color {
        if isSelected {
            return Color.blue.opacity(0.11)
        }
        if let e = entry, e.overtimeMinutes > 0 {
            if settings.mode != .compOff && (allocation?.isFullyConvertedToCompOff ?? e.convertOvertimeToCompOff) {
                return Color.purple.opacity(0.08)
            }
            return rateColor(e.rateType).opacity(0.07)
        }
        if let e = entry, e.compOffUsedMinutes > 0 {
            return Color.purple.opacity(0.08)
        }
        return Color(nsColor: .textBackgroundColor).opacity(0.55)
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

    private func specialBadgeColor(_ kind: SpecialDayKind) -> Color {
        switch kind {
        case .statutoryHoliday: return .red
        case .holidayRest: return .orange
        case .makeupWorkday: return .indigo
        }
    }
}

// MARK: - 3-Second Quick Day Editor

struct QuickDayEditorView: View {
    @Bindable var vm: AppViewModel

    @State private var inputMode: Int = 0 // 0 = 快捷小时, 1 = 起止时间
    @State private var startTimeStr: String = "19:00"
    @State private var endTimeStr: String = "21:30"
    @State private var breakMinutesStr: String = "0"

    @State private var showMoreDetails: Bool = false
    @State private var compOffUsedStr: String = "0"
    @State private var allowanceStr: String = "0"
    @State private var deductionStr: String = "0"
    @State private var noteStr: String = ""

    private let presetColumns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 4)

    var body: some View {
        let entry = vm.selectedEntry
        let eff = vm.effectiveCycleSettings
        let alloc = vm.cycleSummary.entryAllocations[entry.dateKey]
        let dateObj = DateKeyHelper.date(fromKey: vm.selectedDateKey) ?? Date()
        let special = HolidayCalendar.info(forDateKey: vm.selectedDateKey)
        let specialSuffix = special.map { " · \($0.name)" } ?? ""
        let dayHeader = "\(vm.selectedDateKey.dropFirst(5)) \(DateKeyHelper.weekdayChineseLabel(for: dateObj))\(specialSuffix)"

        VStack(alignment: .leading, spacing: 9) {
            // 标题 + 倍率类型 + 清除
            HStack(spacing: 6) {
                Text(dayHeader)
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)

                Picker("", selection: Binding(
                    get: { entry.rateType },
                    set: { vm.setRateType($0) }
                )) {
                    ForEach(OvertimeRateType.allCases) { rt in
                        Text("\(rt.shortLabel)\(String(format: "%.1fx", eff.multiplier(for: rt)))").tag(rt)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)

                if !entry.isEffectivelyEmpty {
                    Button {
                        vm.clearSelectedDay()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.borderless)
                    .help("清空当天记录")
                }
            }

            // 班次快捷标签
            HStack(spacing: 4) {
                ForEach(ShiftTag.allCases) { tag in
                    let active = entry.shiftTag == tag
                    Button {
                        vm.setShiftTag(tag)
                    } label: {
                        Text(tag.label)
                            .font(.system(size: 11, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? .white : .secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(
                                Capsule().fill(active ? Color.blue : Color.secondary.opacity(0.12))
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            // 模式切换：3秒快捷点选 vs 精确起止时间 + 连录自动跳下一天开关
            HStack(spacing: 6) {
                Text(eff.mode == .hourly ? "当日工时：" : "加班时长：")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("\(OvertimeCalculator.formatHours(entry.overtimeMinutes)) 小时")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(.blue)
                if eff.mode != .compOff && entry.overtimeMinutes > 0 {
                    let pay = alloc?.pay ?? OvertimeCalculator.payForEntry(entry, settings: eff)
                    if alloc?.isFullyConvertedToCompOff == true || entry.convertOvertimeToCompOff {
                        let label: String = {
                            if entry.convertOvertimeToCompOff { return "· 手动转调 ¥0" }
                            if let a = alloc, a.dailyCutoffCompOffMinutes > 0 && a.overflowCompOffMinutes == 0 {
                                let cutoffLabel = eff.dailyPaidCutoffTime ?? "21:30"
                                return "· \(cutoffLabel)后转调 ¥0"
                            }
                            return "· 超额转调 ¥0"
                        }()
                        Text(label)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.purple)
                    } else if let a = alloc, a.isPartiallyConvertedToCompOff {
                        Text("· ¥\(OvertimeCalculator.formatMoney(pay))")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.orange)
                        Text("· 转调+\(OvertimeCalculator.formatHours(a.compOffEarnedMinutes))h")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.purple)
                    } else {
                        Text("· ¥\(OvertimeCalculator.formatMoney(pay))")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.orange)
                    }
                }
                if entry.compOffUsedMinutes > 0 {
                    Text("· 调休-\(OvertimeCalculator.formatHours(entry.compOffUsedMinutes))h")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.purple)
                }
                Spacer()

                if inputMode == 0 {
                    Button {
                        vm.toggleAutoAdvance()
                    } label: {
                        Text(vm.settings.autoAdvanceAfterQuickSelect ? "连录✓" : "连录")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(vm.settings.autoAdvanceAfterQuickSelect ? .white : .secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                Capsule().fill(vm.settings.autoAdvanceAfterQuickSelect ? Color.teal : Color.secondary.opacity(0.14))
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("开启后每次点选快捷工时自动跳到下一天")
                }

                Picker("", selection: $inputMode) {
                    Text("快捷选").tag(0)
                    Text("起止时间").tag(1)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.mini)
                .frame(width: 108)
            }

            if inputMode == 0 {
                // 3 秒大按钮网格（所有尺寸/背景/contentShape 放在 Button label 内，确保整块区域均可点击）
                LazyVGrid(columns: presetColumns, spacing: 5) {
                    ForEach(vm.settings.quickHourPresets, id: \.self) { preset in
                        let presetMin = Int((preset * 60.0).rounded())
                        let isSelected = entry.overtimeMinutes == presetMin && presetMin > 0
                        Button {
                            vm.setQuickHours(preset)
                        } label: {
                            Text("\(OvertimeCalculator.formatHours(presetMin))h")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(isSelected ? .white : .primary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(isSelected ? Color.blue : Color(nsColor: .textBackgroundColor))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 7)
                                                .stroke(isSelected ? Color.blue : Color.primary.opacity(0.1), lineWidth: 1)
                                        )
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 精细微调行
                HStack(spacing: 6) {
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

                Text("⌨ 快捷键：方向键 ←→↑↓ 切日期 · 数字 1-9 秒记整点 · +/- 调半小时 · ⌫ 清零")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            } else {
                // 精确起止时间输入（自动识别跨夜）
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("开始 (HH:MM)").font(.system(size: 10)).foregroundStyle(.secondary)
                            TextField("19:00", text: $startTimeStr)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("结束 (早于开始=次日)").font(.system(size: 10)).foregroundStyle(.secondary)
                            TextField("21:30", text: $endTimeStr)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("休(分)").font(.system(size: 10)).foregroundStyle(.secondary)
                            TextField("0", text: $breakMinutesStr)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 52)
                                .font(.system(size: 12, design: .monospaced))
                        }
                        VStack {
                            Spacer()
                            Button("应用") {
                                vm.applyTimeRange(
                                    start: startTimeStr,
                                    end: endTimeStr,
                                    breakMinutes: Int(breakMinutesStr) ?? 0
                                )
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                }
            }

            if eff.mode != .compOff && entry.overtimeMinutes > 0 {
                let hasAutoComp = (alloc?.dailyCutoffCompOffMinutes ?? 0) > 0 || (alloc?.overflowCompOffMinutes ?? 0) > 0
                let isClockCutoff = entry.startTime != nil && entry.endTime != nil && eff.dailyPaidCutoffTime != nil
                let cutoffTag = isClockCutoff
                    ? "\(eff.dailyPaidCutoffTime!)后"
                    : "超单日\(OvertimeCalculator.formatHours(Int((eff.dailyWeekdayPaidCapHours * 60).rounded())))h"

                HStack(spacing: 6) {
                    Image(systemName: entry.convertOvertimeToCompOff ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.triangle.2.circlepath")
                        .font(.system(size: 11.5))
                        .foregroundStyle(entry.convertOvertimeToCompOff || hasAutoComp ? Color.purple : Color.secondary)
                    if entry.convertOvertimeToCompOff {
                        Text("当日已手动转调休（不算加班费，不占计薪上限）")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.purple)
                            .lineLimit(1)
                    } else if let a = alloc, a.dailyCutoffCompOffMinutes > 0 && a.overflowCompOffMinutes > 0 {
                        Text("\(cutoffTag)转调 \(OvertimeCalculator.formatHours(a.dailyCutoffCompOffMinutes))h + 月上限超额转调 \(OvertimeCalculator.formatHours(a.overflowCompOffMinutes))h")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.purple)
                            .lineLimit(1)
                    } else if let a = alloc, a.dailyCutoffCompOffMinutes > 0 {
                        if a.paidMinutes > 0 {
                            Text("\(cutoffTag)不计薪：计薪 \(OvertimeCalculator.formatHours(a.paidMinutes))h · 转调 \(OvertimeCalculator.formatHours(a.dailyCutoffCompOffMinutes))h")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.purple)
                                .lineLimit(1)
                        } else {
                            Text("全段位于\(cutoffTag)，当日 \(OvertimeCalculator.formatHours(a.dailyCutoffCompOffMinutes))h 自动转调")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.purple)
                                .lineLimit(1)
                        }
                    } else if let a = alloc, a.overflowCompOffMinutes > 0 {
                        if a.paidMinutes > 0 {
                            Text("超出月上限：计薪 \(OvertimeCalculator.formatHours(a.paidMinutes))h · 自动转调 \(OvertimeCalculator.formatHours(a.overflowCompOffMinutes))h")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.purple)
                                .lineLimit(1)
                        } else {
                            Text("已达月计薪上限，当日 \(OvertimeCalculator.formatHours(a.overflowCompOffMinutes))h 自动转入调休")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.purple)
                                .lineLimit(1)
                        }
                    } else {
                        Text("不想算钱？可将当天加班直接转存为可调休时长")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button {
                        vm.toggleSelectedConvertToCompOff()
                    } label: {
                        Text(entry.convertOvertimeToCompOff ? "已转调休 ✓" : "转为调休")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(entry.convertOvertimeToCompOff ? .white : .purple)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(
                                Capsule()
                                    .fill(entry.convertOvertimeToCompOff ? Color.purple : Color.purple.opacity(0.12))
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(entry.convertOvertimeToCompOff || hasAutoComp ? Color.purple.opacity(0.08) : Color.secondary.opacity(0.06))
                )
            }

            // 折叠区：补贴 / 扣款 / 调休扣减 / 备注（有值时在标题直接预览，无需点开也能看见）
            DisclosureGroup(extrasHeaderTitle(for: entry), isExpanded: $showMoreDetails) {
                VStack(spacing: 7) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("请调休 (小时)").font(.system(size: 10)).foregroundStyle(.secondary)
                            TextField("0", text: $compOffUsedStr)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("当日补贴 (¥)").font(.system(size: 10)).foregroundStyle(.secondary)
                            TextField("0", text: $allowanceStr)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("当日扣款 (¥)").font(.system(size: 10)).foregroundStyle(.secondary)
                            TextField("0", text: $deductionStr)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                        }
                    }
                    HStack(spacing: 6) {
                        TextField("备注（如：项目上线 / 夜班餐补）", text: $noteStr)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                        Button("保存") {
                            vm.updateExtras(
                                compOffUsedHours: Double(compOffUsedStr) ?? 0,
                                allowance: Double(allowanceStr) ?? 0,
                                deduction: Double(deductionStr) ?? 0,
                                note: noteStr
                            )
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
                .padding(.top, 6)
            }
            .font(.system(size: 11.5, weight: .medium))
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 11)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 11)
                        .stroke(Color.primary.opacity(0.07), lineWidth: 1)
                )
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
        compOffUsedStr = entry.compOffUsedMinutes > 0
            ? OvertimeCalculator.formatHours(entry.compOffUsedMinutes)
            : "0"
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
        if tags.isEmpty {
            return "备注 / 补贴扣款 / 请调休"
        }
        return "备注与调休：\(tags.joined(separator: " · "))"
    }
}
