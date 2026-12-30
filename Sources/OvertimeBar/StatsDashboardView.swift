import AppKit
import OvertimeCore
import SwiftUI

struct StatsDashboardView: View {
    @Bindable var vm: AppViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                yearOverviewCard
                recentTrendCard
                monthlyLedgerCard
            }
            .padding(12)
        }
    }

    // MARK: - 1. 年度汇总卡片

    private var yearOverviewCard: some View {
        let ys = vm.currentYearSummary
        let cfg = vm.settings

        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("\(ys.year) 年度加班总览", systemImage: "chart.bar.doc.horizontal")
                    .font(.system(size: 13, weight: .bold))
                Spacer()
                Text("活跃 \(ys.activeMonthsCount) 个周期 · 共 \(ys.recordedDaysCount) 天")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                statBox(
                    title: "年度累计工时",
                    value: "\(OvertimeCalculator.formatHours(ys.totalMinutes))h",
                    sub: "月均 \(String(format: "%.1f", ys.averageMonthlyHours))h",
                    tint: .blue
                )

                if cfg.mode != .compOff {
                    statBox(
                        title: cfg.mode == .hourly ? "年度工时总收入" : "年度累计加班费",
                        value: "¥\(OvertimeCalculator.formatMoney(ys.totalOvertimePay))",
                        sub: "不含固定底薪",
                        tint: .orange
                    )
                } else {
                    let remainDays = Double(vm.cycleSummary.allTimeRemainingCompOffMinutes) / (cfg.hoursPerWorkday * 60.0)
                    statBox(
                        title: "当前剩余可调休",
                        value: String(format: "%.2f天", remainDays),
                        sub: "按 \(OvertimeCalculator.formatHours(Int(cfg.hoursPerWorkday * 60)))h/天折算",
                        tint: .purple
                    )
                }

                statBox(
                    title: "结构分布",
                    value: "平\(OvertimeCalculator.formatHours(ys.weekdayMinutes))h",
                    sub: "周\(OvertimeCalculator.formatHours(ys.weekendMinutes))h · 节\(OvertimeCalculator.formatHours(ys.holidayMinutes))h",
                    tint: .teal
                )
            }

            let cs = vm.cycleSummary
            if cfg.mode != .compOff && (cfg.monthlyPaidOvertimeCapHours > 0 || cfg.dailyPaidCutoffTime != nil || cfg.dailyWeekdayPaidCapHours > 0 || cs.allTimeRemainingCompOffMinutes != 0 || cs.cycleCompOffEarnedMinutes > 0 || cs.cycleCompOffUsedMinutes > 0) {
                let remainMin = cs.allTimeRemainingCompOffMinutes
                let remainDays = Double(remainMin) / (cfg.hoursPerWorkday * 60.0)
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.purple)
                    Text("累计可调休余额：\(OvertimeCalculator.formatHours(remainMin))h（\(String(format: "%.2f", remainDays))天）")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(remainMin >= 0 ? Color.purple : Color.red)
                    Spacer()
                    Text("本期转调 +\(OvertimeCalculator.formatHours(cs.cycleCompOffEarnedMinutes))h · 已休 -\(OvertimeCalculator.formatHours(cs.cycleCompOffUsedMinutes))h")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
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
        .background(cardBackground)
    }

    // MARK: - 2. 近 6 个考勤周期柱状趋势图

    private var recentTrendCard: some View {
        let points = vm.recentTrends
        let maxMinutes = max(360, points.map(\.totalMinutes).max() ?? 360)
        let activeKey = vm.currentCycle.cycleKey

        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("近 6 个考勤周期趋势")
                    .font(.system(size: 12.5, weight: .bold))
                Spacer()
                Text("点击柱子可跳转该月")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .bottom, spacing: 8) {
                ForEach(points) { pt in
                    let isCurrent = pt.cycleKey == activeKey
                    Button {
                        vm.jumpToCycle(year: pt.anchorYear, month: pt.anchorMonth)
                    } label: {
                        VStack(spacing: 4) {
                            Text(pt.totalMinutes > 0 ? "\(OvertimeCalculator.formatHours(pt.totalMinutes))h" : "-")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(isCurrent ? Color.blue : Color.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)

                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.primary.opacity(0.06))
                                    .frame(height: 68)

                                if pt.totalMinutes > 0 {
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(isCurrent ? Color.blue : Color.blue.opacity(0.45))
                                        .frame(height: max(6, 68.0 * Double(pt.totalMinutes) / Double(maxMinutes)))
                                }
                            }

                            Text(pt.shortLabel)
                                .font(.system(size: 10.5, weight: isCurrent ? .bold : .medium))
                                .foregroundStyle(isCurrent ? Color.blue : Color.secondary)

                            if vm.settings.mode != .compOff {
                                Text(pt.overtimePay > 0 ? "¥\(Int(pt.overtimePay.rounded()))" : "¥0")
                                    .font(.system(size: 9))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(11)
        .background(cardBackground)
    }

    // MARK: - 3. 本周期明细流水账单

    private var monthlyLedgerCard: some View {
        let rows = vm.currentCycleRecordedEntries
        let eff = vm.effectiveCycleSettings

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(vm.currentCycle.title) 明细流水（\(rows.count) 天）")
                        .font(.system(size: 12.5, weight: .bold))
                    Text("考勤范围：\(vm.currentCycle.startKey) 至 \(vm.currentCycle.endKey)")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("导出 CSV") {
                    vm.exportCSV()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if rows.isEmpty {
                Text("本考勤周期暂无记录，切回「日历」点选日期即可 3 秒录入。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 22)
            } else {
                let allocations = vm.cycleSummary.entryAllocations
                VStack(spacing: 5) {
                    ForEach(rows) { item in
                        Button {
                            vm.selectedDateKey = item.dateKey
                            vm.activeTab = .calendar
                        } label: {
                            ledgerRow(entry: item, allocation: allocations[item.dateKey], settings: eff)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(11)
        .background(cardBackground)
    }

    private func ledgerRow(entry: DailyEntry, allocation: EntryPayAllocation?, settings: AppSettings) -> some View {
        let dt = DateKeyHelper.date(fromKey: entry.dateKey) ?? Date()
        let wd = DateKeyHelper.weekdayChineseLabel(for: dt)
        let special = HolidayCalendar.info(forDateKey: entry.dateKey)
        let pay = allocation?.pay ?? OvertimeCalculator.payForEntry(entry, settings: settings)

        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text("\(entry.dateKey.dropFirst(5)) \(wd)")
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    if let special {
                        Text(special.shortBadge)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(special.kind == .makeupWorkday ? Color.indigo : Color.red)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 0.5)
                            .background(
                                Capsule().fill((special.kind == .makeupWorkday ? Color.indigo : Color.red).opacity(0.12))
                            )
                    }
                    if let badge = entry.shiftTag.badgeText {
                        Text(badge)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 0.5)
                            .background(RoundedRectangle(cornerRadius: 3).fill(Color.blue))
                    }
                }

                let detailParts = buildDetailParts(entry: entry)
                if !detailParts.isEmpty {
                    Text(detailParts)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 1) {
                HStack(spacing: 4) {
                    if entry.overtimeMinutes > 0 {
                        let fullComp = settings.mode != .compOff && (allocation?.isFullyConvertedToCompOff ?? entry.convertOvertimeToCompOff)
                        Text("+\(OvertimeCalculator.formatHours(entry.overtimeMinutes))h · \(entry.rateType.shortLabel)\(String(format: "%.1fx", settings.multiplier(for: entry.rateType)))")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .foregroundStyle(fullComp ? Color.purple : Color.blue)
                    }
                    if entry.compOffUsedMinutes > 0 {
                        Text("已休-\(OvertimeCalculator.formatHours(entry.compOffUsedMinutes))h")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.purple)
                    }
                }

                if settings.mode != .compOff && entry.overtimeMinutes > 0 {
                    HStack(spacing: 4) {
                        if pay > 0 {
                            Text("¥\(OvertimeCalculator.formatMoney(pay))")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.orange)
                        }
                        if let a = allocation, a.manualCompOffMinutes > 0 {
                            Text("手动转调+\(OvertimeCalculator.formatHours(a.manualCompOffMinutes))h")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.purple)
                        } else if let a = allocation {
                            if a.dailyCutoffCompOffMinutes > 0 {
                                let isClock = entry.startTime != nil && entry.endTime != nil && settings.dailyPaidCutoffTime != nil
                                let tag = isClock ? "\(settings.dailyPaidCutoffTime!)后转调" : "超日限转调"
                                Text("\(tag)+\(OvertimeCalculator.formatHours(a.dailyCutoffCompOffMinutes))h")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(.purple)
                            }
                            if a.overflowCompOffMinutes > 0 {
                                Text("月超转调+\(OvertimeCalculator.formatHours(a.overflowCompOffMinutes))h")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(.purple)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(Color(nsColor: .textBackgroundColor).opacity(0.75))
        )
        .contentShape(RoundedRectangle(cornerRadius: 7))
    }

    private func buildDetailParts(entry: DailyEntry) -> String {
        var parts: [String] = []
        if let s = entry.startTime, let e = entry.endTime {
            parts.append("\(s)-\(e)\(entry.crossesMidnight ? "(+1天)" : "")")
        }
        if entry.allowance > 0 {
            parts.append("补贴+¥\(OvertimeCalculator.formatMoney(entry.allowance))")
        }
        if entry.deduction > 0 {
            parts.append("扣款-¥\(OvertimeCalculator.formatMoney(entry.deduction))")
        }
        if !entry.note.isEmpty {
            parts.append(entry.note)
        }
        return parts.joined(separator: " · ")
    }

    private func statBox(title: String, value: String, sub: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(sub)
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .textBackgroundColor).opacity(0.7))
        )
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 11)
            .fill(Color(nsColor: .controlBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .stroke(Color.primary.opacity(0.07), lineWidth: 1)
            )
    }
}
