import OvertimeCore
import SwiftUI
import UIKit

struct iOSSettingsView: View {
    @Bindable var vm: iOSViewModel
    var onPreviewLaunchPoster: (() -> Void)? = nil

    @AppStorage("overtime_show_launch_poster") private var showLaunchPosterEnabled: Bool = true
    @AppStorage("overtime_launch_poster_name") private var launchPosterName: String = "大帅"
    @State private var draft: AppSettings = .default
    @State private var presetsText: String = ""
    @State private var cutoffTimeText: String = ""
    @State private var syncDraft: GitHubSyncConfig = .default
    @State private var showQRScanner: Bool = false
    @State private var showManualSyncFields: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                // 1. Mac <-> iPhone 私有云同步
                Section {
                    Button {
                        showQRScanner = true
                    } label: {
                        Label("扫 Mac 二维码一键配对（推荐）", systemImage: "qrcode.viewfinder")
                            .font(.system(size: 15, weight: .semibold))
                    }

                    Button {
                        if let clip = UIPasteboard.general.string, !clip.isEmpty {
                            _ = vm.applyPairingPayload(clip)
                        } else {
                            vm.showToast("剪贴板为空，请先在 Mac 端复制配对链接", isError: true)
                        }
                    } label: {
                        Label("粘贴 Mac 配对链接", systemImage: "doc.on.clipboard")
                    }

                    Toggle("启用私有 GitHub 自动同步", isOn: $syncDraft.enabled)
                    if syncDraft.enabled {
                        Toggle("修改后自动同步 & 切回前台自动拉取", isOn: $syncDraft.autoSync)
                    }

                    DisclosureGroup("手动配置仓库与 Token", isExpanded: $showManualSyncFields) {
                        TextField("GitHub 用户名（如 your-github-id）", text: $syncDraft.owner)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("私有数据仓库名", text: $syncDraft.repo)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("GitHub 专用 Token", text: $syncDraft.token)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("保存并立即同步") {
                            vm.saveSyncConfig(syncDraft, syncImmediately: true)
                        }
                        .disabled(vm.isSyncing)
                    }

                    if vm.syncConfig.isConfigured {
                        HStack {
                            Button(vm.isSyncing ? "同步中..." : "立即双向同步") {
                                vm.saveSyncConfig(syncDraft, syncImmediately: true)
                            }
                            .disabled(vm.isSyncing)
                            Spacer()
                            Button("测试连接") {
                                vm.testSyncConnection(config: syncDraft)
                            }
                            .disabled(vm.isSyncing)
                        }
                    }
                } header: {
                    Text("Mac ⇄ iPhone 云同步（私有 GitHub）")
                } footer: {
                    if let err = vm.lastSyncError {
                        Text(err).foregroundStyle(.red)
                    } else if let last = vm.syncConfig.lastSyncedAt {
                        Text("已连接 \(vm.syncConfig.repositoryFullName) · 上次同步：\(last.formatted(date: .abbreviated, time: .standard))")
                    } else {
                        Text("在 Mac 版「设置 → 云同步 → iPhone 扫码配对」点开二维码，用上方扫码按钮一扫即可同步全部记录。")
                    }
                }

                // 2. 记账与算薪模式
                Section("记账与算薪模式") {
                    Picker("模式", selection: $draft.mode) {
                        ForEach(AccountingMode.allCases) { mode in
                            Text(mode.shortTitle).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text(draft.mode.summaryDescription)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if draft.mode != .compOff {
                    Section("薪资与倍率") {
                        if draft.mode == .standard {
                            doubleFieldRow("月底薪（元）", value: $draft.baseSalary)
                            Toggle("手动指定基础时薪", isOn: $draft.useCustomHourlyRate)
                            if draft.useCustomHourlyRate {
                                doubleFieldRow("自定义时薪（元/h）", value: $draft.customHourlyRate)
                            } else {
                                HStack {
                                    Text("自动换算时薪").foregroundStyle(.secondary)
                                    Spacer()
                                    Text("¥\(String(format: "%.2f", draft.effectiveHourlyRate))/h")
                                        .fontWeight(.bold)
                                        .foregroundStyle(.blue)
                                }
                            }
                        } else {
                            doubleFieldRow("小时单价（元/h）", value: $draft.customHourlyRate)
                            Toggle("叠加平时/周末/节假日倍率", isOn: $draft.hourlyModeUsesMultipliers)
                        }

                        if draft.mode == .standard || draft.hourlyModeUsesMultipliers {
                            doubleFieldRow("平时倍率", value: $draft.weekdayMultiplier)
                            doubleFieldRow("周末倍率", value: $draft.weekendMultiplier)
                            doubleFieldRow("法定节假日倍率", value: $draft.holidayMultiplier)
                        }

                        doubleFieldRow("月固定津贴（元）", value: $draft.fixedMonthlyAllowance)
                        doubleFieldRow("月固定扣款（元）", value: $draft.fixedMonthlyDeduction)
                    }

                    Section {
                        HStack(spacing: 8) {
                            ForEach([(0.0, "无上限"), (36.0, "36h"), (60.0, "60h")], id: \.0) { val, label in
                                let active = abs(draft.monthlyPaidOvertimeCapHours - val) < 0.01
                                Button {
                                    draft.monthlyPaidOvertimeCapHours = val
                                } label: {
                                    Text(label)
                                        .font(.system(size: 13, weight: active ? .bold : .medium))
                                        .foregroundStyle(active ? .white : .primary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(active ? Color.blue : Color(.tertiarySystemFill))
                                        )
                                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        doubleFieldRow("月度计薪上限（小时，0=不限）", value: $draft.monthlyPaidOvertimeCapHours)

                        HStack(spacing: 8) {
                            ForEach([("", "不限"), ("21:30", "21:30 截断"), ("22:00", "22:00")], id: \.0) { val, label in
                                let active = (AppSettings.normalizedCutoffTime(cutoffTimeText) ?? "") == val
                                Button {
                                    cutoffTimeText = val
                                    if val == "21:30" && draft.dailyWeekdayPaidCapHours == 0 {
                                        draft.dailyWeekdayPaidCapHours = 3.0
                                    }
                                } label: {
                                    Text(label)
                                        .font(.system(size: 13, weight: active ? .bold : .medium))
                                        .foregroundStyle(active ? .white : .primary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(active ? Color.purple : Color(.tertiarySystemFill))
                                        )
                                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        HStack {
                            Text("每日最晚计薪时间（留空=不限）")
                            Spacer()
                            TextField("21:30", text: $cutoffTimeText)
                                .keyboardType(.numbersAndPunctuation)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 100)
                        }

                        HStack(spacing: 8) {
                            ForEach([(0.0, "不限"), (3.0, "3h (18:30~21:30)"), (3.5, "3.5h")], id: \.0) { val, label in
                                let active = abs(draft.dailyWeekdayPaidCapHours - val) < 0.01
                                Button {
                                    draft.dailyWeekdayPaidCapHours = val
                                } label: {
                                    Text(label)
                                        .font(.system(size: 12.5, weight: active ? .bold : .medium))
                                        .foregroundStyle(active ? .white : .primary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(active ? Color.purple : Color(.tertiarySystemFill))
                                        )
                                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        doubleFieldRow("平时单日上限（快捷选，0=不限）", value: $draft.dailyWeekdayPaidCapHours)
                    } header: {
                        Text("计薪上限与超额转调休")
                    } footer: {
                        Text("所有日期（含周末/节假日）起止时间或打卡超过最晚计薪时间均自动转调休；平时快捷选按单日上限封顶，转调部分不占月度上限。法定节假日(3x)在截止时间内的部分必算加班费。")
                    }
                }

                // 3. 考勤周期
                Section {
                    Picker("考勤起始日", selection: $draft.cycleStartDay) {
                        Text("每月 1 日（自然月）").tag(1)
                        ForEach(2...28, id: \.self) { day in
                            Text("每月 \(day) 日起算").tag(day)
                        }
                    }
                    doubleFieldRow("每日标准工时（小时）", value: $draft.hoursPerWorkday)
                    doubleFieldRow("月度健康上限（小时）", value: $draft.monthlyHealthLimitHours)
                } header: {
                    Text("考勤周期与工时规则")
                }

                // 4. 显示偏好与开屏海报
                Section("日历显示与快捷按钮") {
                    Toggle("日历格显示预估金额", isOn: $draft.showMoneyOnCalendar)
                    Toggle("日历格显示班次角标", isOn: $draft.showShiftBadgeOnCalendar)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("快捷小时按钮（逗号分隔）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("0.5,1,1.5,2,2.5,3,4,8", text: $presetsText)
                            .keyboardType(.numbersAndPunctuation)
                    }
                }

                Section {
                    Toggle("启动显示开屏暖心海报", isOn: $showLaunchPosterEnabled)
                    HStack {
                        Text("开屏昵称")
                        Spacer()
                        TextField("留空显示「今天也辛苦了」", text: $launchPosterName)
                            .multilineTextAlignment(.trailing)
                    }
                    Button {
                        onPreviewLaunchPoster?()
                    } label: {
                        Label("立即预览开屏海报", systemImage: "sparkles.rectangle.stack")
                    }
                } header: {
                    Text("专属开屏海报")
                } footer: {
                    Text("冷启动时短暂展示约 2 秒后自动淡入主界面，轻点屏幕可随时跳过。")
                }

                Section {
                    Button {
                        applySettings()
                    } label: {
                        Text("保存设置并同步")
                            .font(.system(size: 15, weight: .bold))
                            .frame(maxWidth: .infinity)
                    }
                }

                // 5. 导出分享
                Section("数据导出（零广告 · 本地优先）") {
                    if let csvURL = vm.makeCSVExportURL() {
                        ShareLink(item: csvURL) {
                            Label("导出本周期 CSV 账单", systemImage: "tablecells")
                        }
                    }
                    if let jsonURL = vm.makeJSONBackupURL() {
                        ShareLink(item: jsonURL) {
                            Label("导出全量 JSON 备份", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .navigationTitle("设置与云同步")
            .navigationBarTitleDisplayMode(.inline)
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
            .sheet(isPresented: $showQRScanner) {
                QRScannerSheet { code in
                    _ = vm.applyPairingPayload(code)
                }
            }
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

    private func doubleFieldRow(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0", value: value, format: .number)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 100)
        }
    }
}
