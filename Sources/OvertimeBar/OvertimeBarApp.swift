import AppKit
import OvertimeCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var viewModel: AppViewModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.activate()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            viewModel?.ensureDesktopWidgetAttached()
            NSApplication.shared.activate()
            for window in NSApplication.shared.windows where window.canBecomeMain {
                window.center()
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // 关闭桌面窗口后依然常驻顶部菜单栏与桌面小组件，不退出
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NSApplication.shared.activate()
        if !flag {
            for window in sender.windows where window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
            }
        }
        return true
    }
}

@main
struct OvertimeBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var vm = AppViewModel()

    var body: some Scene {
        Window("安心记 · 菜单栏加班日历", id: "standalone") {
            RootPopoverView(vm: vm, isStandaloneWindow: true)
                .onAppear {
                    appDelegate.viewModel = vm
                }
        }
        .windowResizability(.contentSize)

        MenuBarExtra {
            RootPopoverView(vm: vm, isStandaloneWindow: false)
                .onAppear {
                    appDelegate.viewModel = vm
                }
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
