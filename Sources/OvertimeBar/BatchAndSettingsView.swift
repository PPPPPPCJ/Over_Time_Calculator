import AppKit
import OvertimeCore
import SwiftUI

// MARK: - 批量记加班视图

struct BatchEntryView: View {
    @Bindable var vm: AppViewModel

    @State private var selectedKeys: Set<String> = []
    @State private var hours: Double = 2.0
    @State private var shiftTag: ShiftTag = .normal
    @State private var rateMode: Int = 0 // 0=自动按星期, 1=工作日, 2=周末, 3=节假日
    @State private var note: String = ""

    private let weekdayTitles = ["一", "二", "三", "四", "五", "六", "日"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("批量记加班（已选 \(selectedKeys.count) 天）")
                            .font(.system(size: 14, weight: .bold))
                        Text("点选日期或一键全选本周期工作日，统一批量写入")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                // 快捷多选按钮
                HStack(spacing: 6) {
                    Button("全选工作日") {
                        let dates = DateKeyHelper.allDates(in: vm.currentCycle)
                        selectedKeys = Set(
                            dates
                                .filter { DateKeyHelper.defaultRateType(for: $0) == .weekday }
                                .map { DateKeyHelper.dateKey(from: $0) }
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("全选周末") {
                        let dates = DateKeyHelper.allDates(in: vm.currentCycle)
                        selectedKeys = Set(
                            dates
                                .filter { DateKeyHelper.defaultRateType(for: $0) == .weekend }
                                .map { DateKeyHelper.dateKey(from: $0) }
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    Button("清空选择") {
                        selectedKeys.removeAll()
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11.5))
                }

                // 多选迷你日历
                VStack(spacing: 5) {
                    LazyVGrid(columns: columns, spacing: 4) {
                        ForEach(weekdayTitles, id: \.self) { label in
                            Text(label)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }

                    LazyVGrid(columns: columns, spacing: 4) {
                        ForEach(Array(vm.gridDays.enumerated()), id: \.offset) { _, dateOpt in
                            if let date = dateOpt {
                                let key = DateKeyHelper.dateKey(from: date)
                                let picked = selectedKeys.contains(key)
                                let dayNum = DateKeyHelper.gregorian.component(.day, from: date)
                                Button {
                                    if picked {
                                        selectedKeys.remove(key)
                                    } else {
                                        selectedKeys.insert(key)
                                    }
                                } label: {
                                    Text("\(dayNum)")
                                        .font(.system(size: 12, weight: picked ? .bold : .medium))
                                        .foregroundStyle(picked ? .white : .primary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 32)
                                        .background(
                                            RoundedRectangle(cornerRadius: 7)
                                                .fill(picked ? Color.blue : Color(nsColor: .textBackgroundColor))
                                        )
                                }
                                .buttonStyle(.plain)
                            } else {
                                Color.clear.frame(height: 32)
                            }
                        }
                    }
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )

                // 批量参数设置
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("每天工时：\(String(format: "%.1f", hours)) 小时")
                            .font(.system(size: 12.5, weight: .semibold))
                        Spacer()
                        Stepper("", value: $hours, in: 0...24, step: 0.5)
                            .labelsHidden()
                    }

                    HStack(spacing: 5) {
                        ForEach([1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 8.0], id: \.self) { h in
                            Button("\(OvertimeCalculator.formatHours(Int(h * 60)))h") {
                                hours = h
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }

                    Picker("班次标记", selection: $shiftTag) {
                        ForEach(ShiftTag.allCases) { tag in
                            Text(tag.label).tag(tag)
                        }
                    }
                    .font(.system(size: 12))

                    Picker("倍率类型", selection: $rateMode) {
                        Text("自动按星期判断（推荐）").tag(0)
                        Text("统一记为工作日").tag(1)
                        Text("统一记为周末").tag(2)
                        Text("统一记为法定节假日").tag(3)
                    }
                    .font(.system(size: 12))

                    TextField("统一备注（留空则保留原备注）", text: $note)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))

                    Button {
                        let overrideType: OvertimeRateType? = switch rateMode {
                        case 1: .weekday
                        case 2: .weekend
                        case 3: .holiday
                        default: nil
                        }
                        vm.applyBatch(
                            dateKeys: Array(selectedKeys).sorted(),
                            hours: hours,
                            shiftTag: shiftTag,
                            overrideRateType: overrideType,
                            note: note
                        )
                        selectedKeys.removeAll()
                    } label: {
                        Text("确认批量写入（\(selectedKeys.count) 天）")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(selectedKeys.isEmpty)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
            }
            .padding(12)
        }
    }
}

// MARK: - 全量可配置设置页

struct SettingsPanelView: View {
    @Bindable var vm: AppViewModel

    @State private var draft: AppSettings = .default
    @State private var presetsText: String = ""
    @State private var cutoffTimeText: String = ""
    @State private var syncDraft: GitHubSyncConfig = .default
    @State private var showQRPairingSheet: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // 1. 计薪 / 记录模式
                settingsSection("记账与算薪模式") {
                    Picker("模式", selection: $draft.mode) {
                        ForEach(AccountingMode.allCases) { mode in
                            Text(mode.shortTitle).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text(draft.mode.summaryDescription)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                // 2. 薪资与倍率参数（随模式动态显示）
                if draft.mode != .compOff {
                    settingsSection("薪资与倍率设置") {
                        if draft.mode == .standard {
                            numberRow("月底薪（元）", value: $draft.baseSalary)
                            Toggle("手动指定基础时薪（不按底薪÷21.75÷每日工时自动算）", isOn: $draft.useCustomHourlyRate)
                                .font(.system(size: 11.5))

                            if draft.useCustomHourlyRate {
                                numberRow("自定义基础时薪（元/小时）", value: $draft.customHourlyRate)
                            } else {
                                HStack {
                                    Text("自动换算基础时薪")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("¥\(String(format: "%.2f", draft.effectiveHourlyRate))/小时")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(.blue)
                                }
                            }
                        } else {
                            numberRow("小时单价（元/小时）", value: $draft.customHourlyRate)
                            Toggle("小时工同时叠加平时/周末/节假日倍率", isOn: $draft.hourlyModeUsesMultipliers)
                                .font(.system(size: 11.5))
                        }

                        if draft.mode == .standard || draft.hourlyModeUsesMultipliers {
                            HStack(spacing: 8) {
                                compactDoubleField("平时倍率", value: $draft.weekdayMultiplier)
                                compactDoubleField("周末倍率", value: $draft.weekendMultiplier)
                                compactDoubleField("节日倍率", value: $draft.holidayMultiplier)
                            }
                        }

                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("月度计薪加班上限（小时，0=不限）")
                                    .font(.system(size: 12))
                                Spacer()
                                TextField("", value: $draft.monthlyPaidOvertimeCapHours, format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 72)
                                    .font(.system(size: 12, design: .monospaced))
                            }
                            HStack(spacing: 6) {
                                ForEach([(0.0, "无上限"), (36.0, "36h"), (60.0, "60h")], id: \.0) { val, label in
                                    let active = abs(draft.monthlyPaidOvertimeCapHours - val) < 0.01
                                    Button {
                                        draft.monthlyPaidOvertimeCapHours = val
                                    } label: {
                                        Text(label)
                                            .font(.system(size: 11, weight: active ? .bold : .medium))
                                            .foregroundStyle(active ? .white : .primary)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .background(
                                                Capsule().fill(active ? Color.blue : Color.secondary.opacity(0.14))
                                            )
                                            .contentShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                                Spacer()
                            }
                            Text("法定节假日(3x)必算加班费并计入上限；平时/周末超出部分不算钱，自动转入可调休余额。")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("每日最晚计薪时间（留空=不限）")
                                    .font(.system(size: 12))
                                Spacer()
                                TextField("21:30", text: $cutoffTimeText)
                                    .textFieldStyle(.roundedBorder)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 72)
                                    .font(.system(size: 12, design: .monospaced))
                            }
                            HStack(spacing: 6) {
                                ForEach([("", "不限"), ("21:30", "21:30"), ("22:00", "22:00")], id: \.0) { val, label in
                                    let active = (AppSettings.normalizedCutoffTime(cutoffTimeText) ?? "") == val
                                    Button {
                                        cutoffTimeText = val
                                        if val == "21:30" && draft.dailyWeekdayPaidCapHours == 0 {
                                            draft.dailyWeekdayPaidCapHours = 3.0
                                        }
                                    } label: {
                                        Text(label)
                                            .font(.system(size: 11, weight: active ? .bold : .medium))
                                            .foregroundStyle(active ? .white : .primary)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .background(
                                                Capsule().fill(active ? Color.purple : Color.secondary.opacity(0.14))
                                            )
                                            .contentShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                                Spacer()
                            }

                            HStack {
                                Text("平时单日计薪上限（快捷选，0=不限）")
                                    .font(.system(size: 12))
                                Spacer()
                                TextField("", value: $draft.dailyWeekdayPaidCapHours, format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 72)
                                    .font(.system(size: 12, design: .monospaced))
                            }
                            HStack(spacing: 6) {
                                ForEach([(0.0, "不限"), (3.0, "3h (18:30~21:30)"), (3.5, "3.5h")], id: \.0) { val, label in
                                    let active = abs(draft.dailyWeekdayPaidCapHours - val) < 0.01
                                    Button {
                                        draft.dailyWeekdayPaidCapHours = val
                                    } label: {
                                        Text(label)
                                            .font(.system(size: 11, weight: active ? .bold : .medium))
                                            .foregroundStyle(active ? .white : .primary)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(
                                                Capsule().fill(active ? Color.purple : Color.secondary.opacity(0.14))
                                            )
                                            .contentShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                                Spacer()
                            }
                            Text("所有日期（含周末/节假日）起止时间或打卡超过最晚计薪时间均自动转调休；平时快捷选按单日上限封顶，转调部分不占月度上限。")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Divider()
                        numberRow("每月固定津贴（全勤/餐补，元）", value: $draft.fixedMonthlyAllowance)
                        numberRow("每月固定扣款（五险一金等，元）", value: $draft.fixedMonthlyDeduction)
                    }
                }

                // 3. 考勤周期与健康线
                settingsSection("考勤周期与工时规则") {
                    HStack {
                        Text("考勤周期起始日")
                            .font(.system(size: 12))
                        Spacer()
                        Picker("", selection: $draft.cycleStartDay) {
                            Text("每月 1 日（自然月）").tag(1)
                            ForEach(2...28, id: \.self) { day in
                                Text("每月 \(day) 日起算").tag(day)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 150)
                    }

                    let previewCycle = DateKeyHelper.cycleRange(
                        anchorYear: vm.anchorYear,
                        anchorMonth: vm.anchorMonth,
                        cycleStartDay: draft.cycleStartDay
                    )
                    Text("当前预览范围：\(previewCycle.startKey) 至 \(previewCycle.endKey)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    numberRow("每日标准工时（小时，用于调休与时薪换算）", value: $draft.hoursPerWorkday)
                    numberRow("月度健康提醒上限（小时）", value: $draft.monthlyHealthLimitHours)
                }

                // 4. 桌面小组件设置
                settingsSection("桌面小组件（一眼看清本月加班时长）") {
                    Toggle("在桌面显示常驻毛玻璃小组件", isOn: $draft.showDesktopWidget)
                        .font(.system(size: 12))

                    Picker("卡片尺寸", selection: $draft.desktopWidgetSize) {
                        ForEach(DesktopWidgetSize.allCases) { sz in
                            Text(sz.label).tag(sz)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(!draft.showDesktopWidget)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("背景不透明度（拖滑块实时生效）")
                                .font(.system(size: 11.5))
                            Spacer()
                            Text("\(Int((draft.desktopWidgetOpacity * 100).rounded()))%")
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(.blue)
                        }
                        Slider(
                            value: Binding(
                                get: { draft.desktopWidgetOpacity },
                                set: { val in
                                    draft.desktopWidgetOpacity = val
                                    vm.updateDesktopWidgetPreferences(opacity: val)
                                }
                            ),
                            in: 0.0...1.0,
                            step: 0.01
                        )
                        .disabled(!draft.showDesktopWidget)
                    }

                    Toggle("始终置顶悬浮（关闭则贴在桌面壁纸层，不遮挡其他窗口）", isOn: $draft.desktopWidgetAlwaysOnTop)
                        .font(.system(size: 11.5))
                        .disabled(!draft.showDesktopWidget)

                    HStack {
                        Toggle("锁定小组件位置（防误拖）", isOn: $draft.desktopWidgetLocked)
                            .font(.system(size: 11.5))
                            .disabled(!draft.showDesktopWidget)
                        Spacer()
                        Button("重置到右上角") {
                            vm.widgetController.resetPositionToTopRight()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(!draft.showDesktopWidget)
                    }
                }

                // 5. iPhone 跨端云同步（私有 GitHub 仓库）
                settingsSection("Mac ⇄ iPhone 云同步（私有 GitHub 仓库）") {
                    Toggle("启用私有 GitHub 自动双向同步", isOn: $syncDraft.enabled)
                        .font(.system(size: 12, weight: .semibold))

                    if syncDraft.enabled {
                        Toggle("每次记账自动同步，并每 5 分钟后台拉取 iPhone 更新", isOn: $syncDraft.autoSync)
                            .font(.system(size: 11.5))

                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("GitHub 用户名").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                TextField("如 your-github-id", text: $syncDraft.owner)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12, design: .monospaced))
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("私有数据仓库名").font(.system(size: 10.5)).foregroundStyle(.secondary)
                                TextField("Over_Time_Calculator_Data", text: $syncDraft.repo)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12, design: .monospaced))
                            }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text("访问令牌（仅授权该私有仓库 Contents 读写）")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("去 GitHub 生成专用 Token") {
                                    if let url = URL(string: "https://github.com/settings/personal-access-tokens/new") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                                .buttonStyle(.link)
                                .font(.system(size: 10.5))
                            }
                            SecureField("粘贴 github_pat_... 或 ghp_...", text: $syncDraft.token)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                        }

                        HStack(spacing: 6) {
                            Button(vm.isSyncing ? "同步中..." : "保存并立即同步") {
                                vm.saveSyncConfig(syncDraft, syncImmediately: true)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(vm.isSyncing)

                            Button("测试连接") {
                                vm.testSyncConnection(config: syncDraft)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(vm.isSyncing)

                            Button("iPhone 扫码配对") {
                                vm.saveSyncConfig(syncDraft, syncImmediately: false)
                                showQRPairingSheet = true
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(!syncDraft.isConfigured)
                        }

                        if let err = vm.lastSyncError {
                            Text(err)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                        } else if let last = vm.syncConfig.lastSyncedAt {
                            Text("上次同步：\(last.formatted(date: .abbreviated, time: .standard)) · \(vm.lastSyncMessage ?? "已同步")")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.green)
                        } else {
                            Text("安全保护：程序会强制检查目标仓库必须是 Private（私有），防止个人记录泄露。")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Button("保存关闭状态") {
                            vm.saveSyncConfig(syncDraft, syncImmediately: false)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                // 6. 启动与后台常驻
                settingsSection("启动方式与后台常驻") {
                    Toggle(
                        "开机自动启动（登录 Mac 后静默显示桌面小组件与菜单栏）",
                        isOn: Binding(
                            get: { vm.launchAtLoginEnabled },
                            set: { vm.setLaunchAtLogin($0) }
                        )
                    )
                    .font(.system(size: 12))

                    VStack(alignment: .leading, spacing: 3) {
                        Text("• 关闭窗口不关小组件：点主窗口左上角红叉（或按 ⌘W）即可隐藏主界面，软件退到后台，桌面小组件与菜单栏图标会一直保留。")
                        Text("• 随时启动/打开：聚焦搜索（⌘+空格搜「安心记」）、启动台/「应用程序」、顶部菜单栏图标，或直接点桌面小组件上的「打开日历」。")
                    }
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                // 6. 菜单栏与日历显示偏好
                settingsSection("菜单栏与日历显示") {
                    Toggle("在顶部菜单栏图标旁显示本周期加班工时", isOn: $draft.showHoursInMenuBar)
                        .font(.system(size: 12))
                    Toggle("在日历格子里显示当天预估金额", isOn: $draft.showMoneyOnCalendar)
                        .font(.system(size: 12))
                    Toggle("在日历格子里显示白班/夜班/请假角标", isOn: $draft.showShiftBadgeOnCalendar)
                        .font(.system(size: 12))

                    VStack(alignment: .leading, spacing: 3) {
                        Text("快捷小时按钮（英文逗号分隔，如 0.5,1,1.5,2,2.5,3,4,8）")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField("0.5,1,1.5,2,2.5,3,4,8", text: $presetsText)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                    }
                }

                Button {
                    applySettings()
                } label: {
                    Text("保存并立即生效")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                // 5. 数据备份与导出
                settingsSection("本地数据与导出（纯本地存储 · 零广告）") {
                    HStack(spacing: 8) {
                        Button("导出 CSV (\(vm.currentCycle.shortSpanText))") { vm.exportCSV() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button("备份 JSON") { vm.exportBackupJSON() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button("导入 JSON") { vm.importBackupJSON() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }

                    HStack {
                        Button("在访达中查看数据文件") { vm.revealDataFolder() }
                            .buttonStyle(.link)
                            .font(.system(size: 11.5))
                        Spacer()
                        Button("完全退出（关闭小组件）") {
                            vm.requestForceQuit()
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                        .controlSize(.small)
                    }
                }
            }
            .padding(12)
        }
        .onAppear {
            draft = vm.settings
            cutoffTimeText = draft.dailyPaidCutoffTime ?? ""
            syncDraft = vm.syncConfig
            presetsText = draft.quickHourPresets
                .map { OvertimeCalculator.formatHours(Int(($0 * 60).rounded())) }
                .joined(separator: ",")
        }
        .onChange(of: vm.settings) { _, updated in
            draft = updated
            cutoffTimeText = updated.dailyPaidCutoffTime ?? ""
            presetsText = updated.quickHourPresets
                .map { OvertimeCalculator.formatHours(Int(($0 * 60).rounded())) }
                .joined(separator: ",")
        }
        .onChange(of: vm.syncConfig) { _, updated in
            syncDraft = updated
        }
        .sheet(isPresented: $showQRPairingSheet) {
            SyncQRPairingSheet(config: vm.syncConfig)
        }
    }

    private func applySettings() {
        let parsedPresets = presetsText
            .split(separator: ",")
            .compactMap { Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { $0 > 0 && $0 <= 24 }

        var finalSettings = draft
        finalSettings.dailyPaidCutoffTime = AppSettings.normalizedCutoffTime(cutoffTimeText)
        if !parsedPresets.isEmpty {
            finalSettings.quickHourPresets = Array(parsedPresets.prefix(8))
        }
        vm.saveSettings(finalSettings)
    }

    private func settingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12.5, weight: .bold))
            content()
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.primary.opacity(0.07), lineWidth: 1)
                )
        )
    }

    private func numberRow(_ label: String, value: Binding<Double>) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
            Spacer()
            TextField("", value: value, format: .number)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 96)
                .font(.system(size: 12, design: .monospaced))
        }
    }

    private func compactDoubleField(_ label: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            TextField("", value: value, format: .number)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
        }
    }
}
