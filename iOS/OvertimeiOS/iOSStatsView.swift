import OvertimeCore
import SwiftUI

struct iOSStatsView: View {
    @Bindable var vm: iOSViewModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    yearOverviewCard
                    recentTrendCard
                    monthlyLedgerCard
                }
                .padding(14)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("统计与对账流水")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let csvURL = vm.makeCSVExportURL() {
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(item: csvURL) {
                            Label("导出CSV", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
        }
    }

    private var yearOverviewCard: some View {
        let ys = vm.currentYearSummary
        let cfg = vm.settings

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("\(ys.year) 年度加班汇总", systemImage: "chart.bar.doc.horizontal")
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                Text("共 \(ys.recordedDaysCount) 天")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                statBox(
                    title: "年度总工时",
                    value: "\(OvertimeCalculator.formatHours(ys.totalMinutes))h",
                    sub: "月均 \(String(format: "%.1f", ys.averageMonthlyHours))h",
                    tint: .blue
                )

                if cfg.mode != .compOff {
                    statBox(
                        title: cfg.mode == .hourly ? "年度总收入" : "年度加班费",
                        value: "¥\(OvertimeCalculator.formatMoney(ys.totalOvertimePay))",
                        sub: "共 \(ys.activeMonthsCount) 个月",
                        tint: .orange
                    )
                } else {
                    let remainDays = Double(vm.cycleSummary.allTimeRemainingCompOffMinutes) / (cfg.hoursPerWorkday * 60.0)
                    statBox(
                        title: "剩余可调休",
                        value: String(format: "%.2f天", remainDays),
                        sub: "累计净余",
                        tint: .purple
                    )
                }
            }

            Text("分类合计：平时 \(OvertimeCalculator.formatHours(ys.weekdayMinutes))h · 周末 \(OvertimeCalculator.formatHours(ys.weekendMinutes))h · 节假日 \(OvertimeCalculator.formatHours(ys.holidayMinutes))h")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)

            let cs = vm.cycleSummary
            if cfg.mode != .compOff && (cfg.monthlyPaidOvertimeCapHours > 0 || cfg.dailyPaidCutoffTime != nil || cfg.dailyWeekdayPaidCapHours > 0 || cs.allTimeRemainingCompOffMinutes != 0 || cs.cycleCompOffEarnedMinutes > 0 || cs.cycleCompOffUsedMinutes > 0) {
                let remainMin = cs.allTimeRemainingCompOffMinutes
                let remainDays = Double(remainMin) / (cfg.hoursPerWorkday * 60.0)
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.purple)
                    Text("累计可调休 \(OvertimeCalculator.formatHours(remainMin))h（\(String(format: "%.2f", remainDays))天）")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(remainMin >= 0 ? Color.purple : Color.red)
                    Spacer()
                    Text("本期转+\(OvertimeCalculator.formatHours(cs.cycleCompOffEarnedMinutes))h / 休-\(OvertimeCalculator.formatHours(cs.cycleCompOffUsedMinutes))h")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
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

    private var recentTrendCard: some View {
        let points = vm.recentTrends
        let maxMinutes = max(360, points.map(\.totalMinutes).max() ?? 360)
        let activeKey = vm.currentCycle.cycleKey

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("近 6 个考勤周期趋势")
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                Text("点柱子可切月份")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .bottom, spacing: 8) {
                ForEach(points) { pt in
                    let isCurrent = pt.cycleKey == activeKey
                    Button {
                        vm.jumpToCycle(year: pt.anchorYear, month: pt.anchorMonth)
                    } label: {
                        VStack(spacing: 5) {
                            Text(pt.totalMinutes > 0 ? "\(OvertimeCalculator.formatHours(pt.totalMinutes))h" : "-")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(isCurrent ? Color.blue : Color.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)

                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color(.tertiarySystemFill))
                                    .frame(height: 82)
                                if pt.totalMinutes > 0 {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(isCurrent ? Color.blue : Color.blue.opacity(0.45))
                                        .frame(height: max(6, 82.0 * Double(pt.totalMinutes) / Double(maxMinutes)))
                                }
                            }

                            Text(pt.shortLabel)
                                .font(.system(size: 12, weight: isCurrent ? .bold : .medium))
                                .foregroundStyle(isCurrent ? Color.blue : Color.secondary)

                            if vm.settings.mode != .compOff {
                                Text(pt.overtimePay > 0 ? "¥\(Int(pt.overtimePay.rounded()))" : "¥0")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private var monthlyLedgerCard: some View {
        let rows = vm.currentCycleRecordedEntries
        let eff = vm.effectiveCycleSettings

        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(vm.currentCycle.title) 明细流水（\(rows.count) 天）")
                    .font(.system(size: 15, weight: .bold))
                Text("范围：\(vm.currentCycle.startKey) 至 \(vm.currentCycle.endKey) · 点击任意行可编辑")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            if rows.isEmpty {
                Text("本周期暂无记录")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else {
                let allocations = vm.cycleSummary.entryAllocations
                VStack(spacing: 8) {
                    ForEach(rows) { entry in
                        Button {
                            vm.selectedDateKey = entry.dateKey
                            vm.selectedTab = .calendar
                        } label: {
                            ledgerRow(entry: entry, allocation: allocations[entry.dateKey], settings: eff)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func ledgerRow(entry: DailyEntry, allocation: EntryPayAllocation?, settings: AppSettings) -> some View {
        let dt = DateKeyHelper.date(fromKey: entry.dateKey) ?? Date()
        let wd = DateKeyHelper.weekdayChineseLabel(for: dt)
        let special = HolidayCalendar.info(forDateKey: entry.dateKey)
        let pay = allocation?.pay ?? OvertimeCalculator.payForEntry(entry, settings: settings)

        return HStack {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text("\(entry.dateKey.dropFirst(5)) \(wd)")
                        .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                    if let special {
                        Text(special.shortBadge)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(special.kind == .makeupWorkday ? Color.indigo : Color.red)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill((special.kind == .makeupWorkday ? Color.indigo : Color.red).opacity(0.12)))
                    }
                    if let badge = entry.shiftTag.badgeText {
                        Text(badge)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 4).fill(Color.blue))
                    }
                }

                let details = buildDetails(entry)
                if !details.isEmpty {
                    Text(details)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 5) {
                    if entry.overtimeMinutes > 0 {
                        let fullComp = settings.mode != .compOff && (allocation?.isFullyConvertedToCompOff ?? entry.convertOvertimeToCompOff)
                        Text("+\(OvertimeCalculator.formatHours(entry.overtimeMinutes))h · \(entry.rateType.shortLabel)\(String(format: "%.1fx", settings.multiplier(for: entry.rateType)))")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(fullComp ? Color.purple : Color.blue)
                    }
                    if entry.compOffUsedMinutes > 0 {
                        Text("已休-\(OvertimeCalculator.formatHours(entry.compOffUsedMinutes))h")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(.purple)
                    }
                }
                if settings.mode != .compOff && entry.overtimeMinutes > 0 {
                    HStack(spacing: 5) {
                        if pay > 0 {
                            Text("¥\(OvertimeCalculator.formatMoney(pay))")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.orange)
                        }
                        if let a = allocation, a.manualCompOffMinutes > 0 {
                            Text("手动转调+\(OvertimeCalculator.formatHours(a.manualCompOffMinutes))h")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(.purple)
                        } else if let a = allocation {
                            if a.dailyCutoffCompOffMinutes > 0 {
                                let isClock = entry.startTime != nil && entry.endTime != nil && settings.dailyPaidCutoffTime != nil
                                let tag = isClock ? "\(settings.dailyPaidCutoffTime!)后转调" : "超日限转调"
                                Text("\(tag)+\(OvertimeCalculator.formatHours(a.dailyCutoffCompOffMinutes))h")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(.purple)
                            }
                            if a.overflowCompOffMinutes > 0 {
                                Text("月超转调+\(OvertimeCalculator.formatHours(a.overflowCompOffMinutes))h")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(.purple)
                            }
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color(.tertiarySystemGroupedBackground))
        )
        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func buildDetails(_ entry: DailyEntry) -> String {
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
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 11.5)).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
            Text(sub).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(.tertiarySystemGroupedBackground))
        )
    }
}
