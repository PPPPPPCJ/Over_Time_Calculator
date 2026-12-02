import AppKit
import OvertimeCore
import SwiftUI

// MARK: - 独立日历主窗口控制器（关闭后不退出进程，保持小组件与菜单栏常驻）

@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    var onMainWindowClosed: (() -> Void)?

    var isVisible: Bool {
        window?.isVisible ?? false
    }

    func show(vm: AppViewModel) {
        if window == nil {
            createWindow(vm: vm)
        }
        guard let window else { return }

        NSApplication.shared.setActivationPolicy(.regular)
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func hideWindow() {
        window?.orderOut(nil)
    }

    private func createWindow(vm: AppViewModel) {
        let rootView = RootPopoverView(vm: vm, isStandaloneWindow: true)
        let hostingController = NSHostingController(rootView: rootView)

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 690),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "安心记加班 · 菜单栏加班日历"
        win.contentViewController = hostingController
        win.isReleasedWhenClosed = false
        win.minSize = NSSize(width: 420, height: 620)
        win.maxSize = NSSize(width: 560, height: 880)
        win.delegate = self
        win.center()

        self.window = win
    }

    func windowWillClose(_ notification: Notification) {
        onMainWindowClosed?()
    }
}

// MARK: - 应用生命周期代理（后台静默启动、防误按 ⌘Q 关闭小组件、重复点击图标唤起窗口）

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let mainWindowController = MainWindowController()
    private var forceTerminateRequested = false
    private var isSystemPoweringOff = false
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStandardMenus()
        setupCalendarKeyboardShortcuts()

        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleSystemPowerOff),
            name: NSWorkspace.willPowerOffNotification,
            object: nil
        )

        let vm = AppViewModel.shared
        vm.registerLifecycleHandlers(
            openMainWindow: { [weak self] in
                self?.openMainWindow()
            },
            forceQuit: { [weak self] in
                self?.requestForceQuit()
            }
        )

        mainWindowController.onMainWindowClosed = { [weak self] in
            self?.enterBackgroundAgentMode()
        }

        let launchInBackground = CommandLine.arguments.contains(LaunchAgentConfig.backgroundArgument)
        if launchInBackground {
            // 开机自启时静默进入后台模式，直接显示桌面小组件与顶部菜单栏，不弹出主窗口打扰
            enterBackgroundAgentMode()
        } else {
            openMainWindow()
        }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            vm.ensureDesktopWidgetAttached()
        }
    }

    func openMainWindow() {
        let vm = AppViewModel.shared
        mainWindowController.show(vm: vm)
        vm.ensureDesktopWidgetAttached()
    }

    func closeMainWindowAndKeepBackground() {
        mainWindowController.hideWindow()
        enterBackgroundAgentMode()
    }

    func enterBackgroundAgentMode() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let vm = AppViewModel.shared
        vm.ensureDesktopWidgetAttached()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            vm.widgetController.syncWithSettings()
        }
    }

    func requestForceQuit() {
        forceTerminateRequested = true
        NSApplication.shared.terminate(nil)
    }

    @objc private func handleSystemPowerOff() {
        isSystemPoweringOff = true
    }

    @objc private func handleOpenCalendarMenu() {
        openMainWindow()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // 关闭日历主窗口后自动退居后台，继续保留桌面小组件与顶部菜单栏
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // 无论桌面小组件是否处于可见状态，再次点击应用图标/聚焦搜索打开都直接唤起日历主窗口
        openMainWindow()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let vm = AppViewModel.shared
        if forceTerminateRequested
            || isSystemPoweringOff
            || isSystemLogoutOrShutdownEvent()
            || !vm.settings.showDesktopWidget
        {
            return .terminateNow
        }

        // 防止用户习惯性按 ⌘Q / 右键程序坞退出时意外把桌面小组件一起关掉
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "要保留桌面小组件和顶部菜单栏吗？"
        alert.informativeText = """
        桌面小组件需要「安心记加班」在后台运行才能持续显示。

        • 平时只需点窗口左上角红叉（或按 ⌘W）即可关闭主窗口，桌面小组件与顶部菜单栏都会继续保留。
        • 如果选择「完全退出」，桌面小组件与顶部菜单栏会同时关闭。
        """
        alert.addButton(withTitle: "仅关闭窗口（保留小组件）")
        alert.addButton(withTitle: "完全退出")
        alert.addButton(withTitle: "取消")

        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn:
            closeMainWindowAndKeepBackground()
            return .terminateCancel
        case .alertSecondButtonReturn:
            forceTerminateRequested = true
            return .terminateNow
        default:
            if !mainWindowController.isVisible {
                enterBackgroundAgentMode()
            }
            return .terminateCancel
        }
    }

    private func isSystemLogoutOrShutdownEvent() -> Bool {
        // AppleEvent kAEQuitReason ('why?') -> 'lgot' / 'rlgo' / 'sdow' / 'rstr'
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              let reason = event.attributeDescriptor(forKeyword: AEKeyword(0x7768793F))
        else {
            return false
        }
        let code = reason.typeCodeValue
        let systemQuitReasons: Set<OSType> = [
            0x6C676F74, // kAELogOut ('lgot')
            0x726C676F, // kAEReallyLogOut ('rlgo')
            0x73646F77, // kAEShutDown ('sdow')
            0x72737472  // kAERestart ('rstr')
        ]
        return systemQuitReasons.contains(code)
    }

    private func setupStandardMenus() {
        let mainMenu = NSMenu()

        // 应用菜单
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "安心记加班")
        let openItem = NSMenuItem(
            title: "打开加班日历",
            action: #selector(handleOpenCalendarMenu),
            keyEquivalent: "o"
        )
        openItem.target = self
        appMenu.addItem(openItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏安心记加班", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = NSMenuItem(
            title: "隐藏其他",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(withTitle: "全部显示", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出安心记加班", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // 文件菜单（确保 ⌘W 顺滑关闭主窗口并保留小组件）
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "文件")
        fileMenu.addItem(withTitle: "关闭窗口（保留小组件）", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // 编辑菜单（确保输入框内 ⌘C / ⌘V / ⌘X / ⌘A / ⌘Z 正常生效）
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // 窗口菜单
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApplication.shared.mainMenu = mainMenu
    }

    /// 日历页键盘秒录监听（仅在未聚焦文本输入框且无 Command/Option/Control 修饰键时生效）
    private func setupCalendarKeyboardShortcuts() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection([.command, .option, .control])
            guard mods.isEmpty else { return event }
            if NSApplication.shared.keyWindow?.firstResponder is NSTextView {
                return event
            }
            let vm = AppViewModel.shared
            guard vm.activeTab == .calendar else { return event }

            switch event.keyCode {
            case 123: // ←
                vm.moveSelectedDate(byDays: -1)
                return nil
            case 124: // →
                vm.moveSelectedDate(byDays: 1)
                return nil
            case 126: // ↑
                vm.moveSelectedDate(byDays: -7)
                return nil
            case 125: // ↓
                vm.moveSelectedDate(byDays: 7)
                return nil
            case 51, 117: // Delete / Forward Delete
                vm.setQuickHours(0)
                return nil
            default:
                break
            }

            if let chars = event.charactersIgnoringModifiers, chars.count == 1 {
                switch chars {
                case "0":
                    vm.setQuickHours(0)
                    return nil
                case "1", "2", "3", "4", "5", "6", "7", "8", "9":
                    if let h = Double(chars) {
                        vm.setQuickHours(h)
                        return nil
                    }
                case "+", "=":
                    vm.adjustMinutes(by: 30)
                    return nil
                case "-":
                    vm.adjustMinutes(by: -30)
                    return nil
                default:
                    break
                }
            }
            return event
        }
    }
}

@main
struct OvertimeBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var vm = AppViewModel.shared

    var body: some Scene {
        MenuBarExtra {
            RootPopoverView(vm: vm, isStandaloneWindow: false)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: vm.activeTimer != nil ? "record.circle.fill" : "calendar.badge.clock")
                if !vm.menuBarText.isEmpty {
                    Text(vm.menuBarText)
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
