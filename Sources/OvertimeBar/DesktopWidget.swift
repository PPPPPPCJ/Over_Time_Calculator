import AppKit
import OvertimeCore
import SwiftUI

// MARK: - 原生毛玻璃背景桥接

struct FrostedGlassBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var alpha: Double = 0.32

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.alphaValue = CGFloat(alpha)
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
        nsView.alphaValue = CGFloat(alpha)
    }
}

// MARK: - 桌面小组件专用无边框面板

final class DesktopWidgetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class DesktopWidgetController: NSObject, NSWindowDelegate {
    private var panel: DesktopWidgetPanel?
    private weak var vm: AppViewModel?
    private var onOpenMainWindow: (() -> Void)?
    private var savePositionTask: Task<Void, Never>?

    func attach(vm: AppViewModel, onOpenMainWindow: @escaping () -> Void) {
        self.vm = vm
        self.onOpenMainWindow = onOpenMainWindow
        syncWithSettings()
    }

    func syncWithSettings() {
        guard let vm else { return }
        if !vm.settings.showDesktopWidget {
            panel?.orderOut(nil)
            return
        }

        if panel == nil {
            createPanel(vm: vm)
        }
        guard let panel else { return }

        // 应用尺寸（以右上角为锚点平滑缩放，避免切换大小时跑偏）
        let targetSize = NSSize(
            width: vm.settings.desktopWidgetSize.width,
            height: vm.settings.desktopWidgetSize.height
        )
        if abs(panel.frame.width - targetSize.width) > 1 || abs(panel.frame.height - targetSize.height) > 1 {
            let old = panel.frame
            var next = NSRect(
                x: old.maxX - targetSize.width,
                y: old.maxY - targetSize.height,
                width: targetSize.width,
                height: targetSize.height
            )
            if let screenFrame = (panel.screen ?? NSScreen.main)?.visibleFrame {
                next.origin.x = min(max(screenFrame.minX + 12, next.origin.x), screenFrame.maxX - next.width - 12)
                next.origin.y = min(max(screenFrame.minY + 12, next.origin.y), screenFrame.maxY - next.height - 12)
            }
            panel.setFrame(next, display: true, animate: true)
        }

        // 层级：贴在桌面壁纸层（在普通应用窗口之下）或置顶悬浮
        if vm.settings.desktopWidgetAlwaysOnTop {
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        } else {
            let desktopLevel = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
            panel.level = NSWindow.Level(rawValue: desktopLevel)
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }

        panel.isMovableByWindowBackground = !vm.settings.desktopWidgetLocked
        panel.hasShadow = vm.settings.desktopWidgetOpacity >= 0.2
        panel.invalidateShadow()
        panel.orderFront(nil)
    }

    func resetPositionToTopRight() {
        guard let vm, let panel else { return }
        let size = NSSize(
            width: vm.settings.desktopWidgetSize.width,
            height: vm.settings.desktopWidgetSize.height
        )
        let origin = defaultTopRightOrigin(for: size)
        panel.setFrame(NSRect(origin: origin, size: size), display: true, animate: true)
        vm.updateDesktopWidgetPosition(x: origin.x, y: origin.y)
    }

    private func createPanel(vm: AppViewModel) {
        let size = NSSize(
            width: vm.settings.desktopWidgetSize.width,
            height: vm.settings.desktopWidgetSize.height
        )
        let origin: NSPoint
        if let savedX = vm.settings.desktopWidgetX, let savedY = vm.settings.desktopWidgetY {
            origin = clampedOrigin(NSPoint(x: savedX, y: savedY), size: size)
        } else {
            origin = defaultTopRightOrigin(for: size)
        }

        let panel = DesktopWidgetPanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.delegate = self
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = true
        panel.isMovableByWindowBackground = !vm.settings.desktopWidgetLocked

        let rootView = DesktopWidgetContentView(
            vm: vm,
            onOpenMainWindow: { [weak self] in
                self?.onOpenMainWindow?()
            },
            onResetPosition: { [weak self] in
                self?.resetPositionToTopRight()
            }
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting

        self.panel = panel
    }

    private func defaultTopRightOrigin(for size: NSSize) -> NSPoint {
        guard let frame = NSScreen.main?.visibleFrame else {
            return NSPoint(x: 900, y: 600)
        }
        return NSPoint(
            x: frame.maxX - size.width - 24,
            y: frame.maxY - size.height - 24
        )
    }

    private func clampedOrigin(_ pt: NSPoint, size: NSSize) -> NSPoint {
        let screens = NSScreen.screens
        let intersectsAny = screens.contains { screen in
            screen.visibleFrame.intersects(NSRect(origin: pt, size: size))
        }
        if intersectsAny {
            return pt
        }
        return defaultTopRightOrigin(for: size)
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel, let vm else { return }
        let origin = panel.frame.origin
        savePositionTask?.cancel()
        savePositionTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            vm.updateDesktopWidgetPosition(x: origin.x, y: origin.y)
        }
    }
}

// MARK: - 桌面小组件 SwiftUI 视图（小卡片 + 中卡片）

struct DesktopWidgetContentView: View {
    @Bindable var vm: AppViewModel
    let onOpenMainWindow: () -> Void
    let onResetPosition: () -> Void

    var body: some View {
        let summary = vm.currentMonthDesktopSummary
        let cfg = vm.settings
        let opacity = cfg.desktopWidgetOpacity

        Group {
            if cfg.desktopWidgetSize == .small {
                smallCard(summary: summary, cfg: cfg)
            } else {
                mediumCard(summary: summary, cfg: cfg)
            }
        }
        .shadow(color: .black.opacity(opacity < 0.5 ? 0.32 : 0.08), radius: 2, y: 1)
        .frame(width: cfg.desktopWidgetSize.width, height: cfg.desktopWidgetSize.height)
        .background(
            ZStack {
                if opacity > 0.01 {
                    FrostedGlassBackground(
                        material: .underWindowBackground,
                        blendingMode: .behindWindow,
                        alpha: opacity
                    )
                }
                // 轻薄液态玻璃高光层，贴近 macOS 26 系统小组件通透质感
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.08 + opacity * 0.04),
                        Color.clear,
                        Color.black.opacity(opacity * 0.14)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.42),
                            Color.white.opacity(0.14),
                            Color.white.opacity(0.24)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .contextMenu {
            widgetContextMenu(cfg: cfg)
        }
    }

    // MARK: - 小卡片（176×176）

    private func smallCard(summary: CycleSummary, cfg: AppSettings) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: vm.activeTimer != nil ? "record.circle.fill" : "calendar.badge.clock")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(vm.activeTimer != nil ? Color.green : Color.blue)
                Text("\(summary.cycle.anchorMonth)月加班")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    onOpenMainWindow()
                } label: {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("打开加班日历")
            }

            Spacer(minLength: 0)

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(OvertimeCalculator.formatHours(summary.totalOvertimeMinutes))
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Text("小时")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }

            if vm.activeTimer != nil {
                HStack(spacing: 4) {
                    Circle().fill(Color.green).frame(width: 6, height: 6)
                    Text("计时中 \(vm.elapsedTimerString)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.green)
                }
            } else {
                progressStrip(summary: summary, cfg: cfg)
            }

            Spacer(minLength: 0)

            HStack {
                Text(secondaryKpiText(summary: summary, cfg: cfg))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(secondaryKpiColor(cfg: cfg))
                    .lineLimit(1)
                Spacer()
                Text("\(summary.recordedDaysCount)天")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            onOpenMainWindow()
        }
    }

    // MARK: - 中卡片（360×176，一眼看清本月工时 + 桌面快捷打卡）

    private func mediumCard(summary: CycleSummary, cfg: AppSettings) -> some View {
        HStack(spacing: 12) {
            // 左栏：核心本月加班时长与健康进度
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    Image(systemName: vm.activeTimer != nil ? "record.circle.fill" : "calendar.badge.clock")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(vm.activeTimer != nil ? Color.green : Color.blue)
                    Text("\(summary.cycle.anchorMonth)月加班时长")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.secondary)
                }

                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(OvertimeCalculator.formatHours(summary.totalOvertimeMinutes))
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text("小时")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                }

                progressStrip(summary: summary, cfg: cfg)

                Spacer(minLength: 0)

                VStack(alignment: .leading, spacing: 2) {
                    Text(secondaryKpiText(summary: summary, cfg: cfg))
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(secondaryKpiColor(cfg: cfg))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    let compEarned = (cfg.mode != .compOff && summary.cycleCompOffEarnedMinutes > 0)
                        ? " · 转+\(OvertimeCalculator.formatHours(summary.cycleCompOffEarnedMinutes))h"
                        : ""
                    let compUsed = summary.cycleCompOffUsedMinutes > 0
                        ? " · 休-\(OvertimeCalculator.formatHours(summary.cycleCompOffUsedMinutes))h"
                        : ""
                    Text("平时 \(OvertimeCalculator.formatHours(summary.weekdayMinutes))h · 周末 \(OvertimeCalculator.formatHours(summary.weekendMinutes))h · 节 \(OvertimeCalculator.formatHours(summary.holidayMinutes))h\(compEarned)\(compUsed)")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .frame(width: 162, alignment: .leading)

            Divider()
                .padding(.vertical, 6)

            // 右栏：今日状态 + 桌面快捷按钮 + 近 7 天柱状条
            VStack(alignment: .leading, spacing: 7) {
                let todayEntry = vm.entries[vm.todayKey]
                HStack {
                    Text("今日 \(vm.todayKey.dropFirst(5))")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let t = todayEntry, t.overtimeMinutes > 0 {
                        Text("已记 +\(OvertimeCalculator.formatHours(t.overtimeMinutes))h")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.blue)
                    } else {
                        Text("今日未记")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }
                }

                // 2×2 桌面快捷按钮
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        widgetActionButton("今日 +1h", icon: "plus.circle.fill", tint: .blue) {
                            vm.quickAddToday(minutes: 60)
                        }
                        widgetActionButton("今日 +2h", icon: "plus.circle.fill", tint: .indigo) {
                            vm.quickAddToday(minutes: 120)
                        }
                    }

                    HStack(spacing: 6) {
                        if vm.activeTimer != nil {
                            widgetActionButton(vm.elapsedTimerString.prefix(5).description, icon: "stop.circle.fill", tint: .green, filled: true) {
                                vm.stopAndSaveLiveTimer()
                            }
                        } else {
                            widgetActionButton("开始计时", icon: "timer", tint: .green) {
                                vm.startLiveTimer()
                            }
                        }
                        widgetActionButton("打开日历", icon: "calendar", tint: .primary) {
                            onOpenMainWindow()
                        }
                    }
                }

                Spacer(minLength: 0)

                // 近 7 天加班节奏条
                lastSevenDaysMiniBars
            }
            .frame(maxWidth: .infinity)
        }
        .padding(14)
    }

    @ViewBuilder
    private func progressStrip(summary: CycleSummary, cfg: AppSettings) -> some View {
        if cfg.mode != .compOff && summary.paidCapMinutes > 0 {
            let denom = max(Double(summary.paidCapMinutes), Double(summary.paidOvertimeMinutes + summary.cycleCompOffEarnedMinutes), 1.0)
            let paidFrac = min(1.0, max(0.0, Double(summary.paidOvertimeMinutes) / denom))
            let compFrac = min(1.0 - paidFrac, max(0.0, Double(summary.cycleCompOffEarnedMinutes) / denom))

            VStack(alignment: .leading, spacing: 3) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.1))
                        HStack(spacing: summary.paidOvertimeMinutes > 0 && summary.cycleCompOffEarnedMinutes > 0 ? 1 : 0) {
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
                .frame(height: 5)

                HStack {
                    Text("计薪上限 \(OvertimeCalculator.formatHours(summary.paidCapMinutes))h")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if summary.cycleCompOffEarnedMinutes > 0 {
                        Text("转调+\(OvertimeCalculator.formatHours(summary.cycleCompOffEarnedMinutes))h")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.purple)
                    } else {
                        Text("\(OvertimeCalculator.formatHours(summary.paidOvertimeMinutes))/\(OvertimeCalculator.formatHours(summary.paidCapMinutes))h")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(summary.paidOvertimeMinutes >= summary.paidCapMinutes ? Color.orange : Color.blue)
                    }
                }
            }
        } else {
            let color: Color = switch summary.healthLevel {
            case .normal: .blue
            case .warning: .orange
            case .exceeded: .red
            }
            let pct = Int((summary.healthUsageRatio * 100).rounded())

            VStack(alignment: .leading, spacing: 3) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.1))
                        Capsule()
                            .fill(color)
                            .frame(width: geo.size.width * min(1.0, max(0.0, summary.healthUsageRatio)))
                    }
                }
                .frame(height: 5)

                HStack {
                    Text("参考上限 \(Int(cfg.monthlyHealthLimitHours))h")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(pct)%")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(color)
                }
            }
        }
    }

    private func secondaryKpiText(summary: CycleSummary, cfg: AppSettings) -> String {
        switch cfg.mode {
        case .standard:
            return "加班费 ¥\(Int(summary.overtimePay.rounded())) · 到手 ¥\(Int(summary.estimatedTotalPay.rounded()))"
        case .hourly:
            return "本周期收入 ¥\(OvertimeCalculator.formatMoney(summary.estimatedTotalPay))"
        case .compOff:
            let days = Double(summary.allTimeRemainingCompOffMinutes) / (cfg.hoursPerWorkday * 60.0)
            return String(format: "剩余可调休 %.2f 天", days)
        }
    }

    private func secondaryKpiColor(cfg: AppSettings) -> Color {
        switch cfg.mode {
        case .standard: return .orange
        case .hourly: return .green
        case .compOff: return .purple
        }
    }

    private func widgetActionButton(
        _ title: String,
        icon: String,
        tint: Color,
        filled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(filled ? .white : tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(filled ? tint : Color.white.opacity(0.11))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.white.opacity(filled ? 0 : 0.14), lineWidth: 0.6)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var lastSevenDaysMiniBars: some View {
        let days = vm.lastSevenDaysActivity
        let maxMin = max(120, days.map(\.minutes).max() ?? 120)

        return HStack(alignment: .bottom, spacing: 5) {
            ForEach(days, id: \.dateKey) { item in
                VStack(spacing: 2) {
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 2.5)
                            .fill(Color.primary.opacity(0.08))
                            .frame(height: 18)
                        if item.minutes > 0 {
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(item.isToday ? Color.blue : Color.blue.opacity(0.55))
                                .frame(height: max(4, 18.0 * Double(item.minutes) / Double(maxMin)))
                        }
                    }
                    Text(item.shortLabel)
                        .font(.system(size: 8.5, weight: item.isToday ? .bold : .regular))
                        .foregroundStyle(item.isToday ? Color.blue : Color.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func widgetContextMenu(cfg: AppSettings) -> some View {
        Button("打开加班日历") {
            onOpenMainWindow()
        }
        Divider()
        Button(cfg.desktopWidgetSize == .small ? "✓ 小卡片（紧凑）" : "小卡片（紧凑）") {
            vm.updateDesktopWidgetPreferences(size: .small)
        }
        Button(cfg.desktopWidgetSize == .medium ? "✓ 中卡片（含快捷打卡）" : "中卡片（含快捷打卡）") {
            vm.updateDesktopWidgetPreferences(size: .medium)
        }
        Divider()
        Menu("背景透明度（当前 \(Int((cfg.desktopWidgetOpacity * 100).rounded()))%）") {
            let presets: [(String, Double)] = [
                ("纯透明（0% · 仅玻璃边框）", 0.0),
                ("极透液态玻璃（15%）", 0.15),
                ("清透玻璃（32% · 推荐）", 0.32),
                ("柔和磨砂（55%）", 0.55),
                ("浓厚毛玻璃（85%）", 0.85)
            ]
            ForEach(presets, id: \.1) { title, value in
                Button(abs(cfg.desktopWidgetOpacity - value) < 0.03 ? "✓ \(title)" : title) {
                    vm.updateDesktopWidgetPreferences(opacity: value)
                }
            }
        }
        Divider()
        Button(cfg.desktopWidgetAlwaysOnTop ? "切换为：贴在桌面壁纸层" : "切换为：置顶悬浮显示") {
            vm.updateDesktopWidgetPreferences(alwaysOnTop: !cfg.desktopWidgetAlwaysOnTop)
        }
        Button(cfg.desktopWidgetLocked ? "解锁位置（允许拖动）" : "锁定当前位置（防误拖）") {
            vm.updateDesktopWidgetPreferences(locked: !cfg.desktopWidgetLocked)
        }
        Button("重置到屏幕右上角") {
            onResetPosition()
        }
        Divider()
        Button("暂时隐藏桌面小组件") {
            vm.updateDesktopWidgetPreferences(visible: false)
        }
    }
}
