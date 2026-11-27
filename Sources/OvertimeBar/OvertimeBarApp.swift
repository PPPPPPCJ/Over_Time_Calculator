import AppKit
import OvertimeCore
import SwiftUI

@main
struct OvertimeBarApp: App {
    @State private var vm = AppViewModel()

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

        Window("安心记 · 菜单栏加班日历", id: "standalone") {
            RootPopoverView(vm: vm, isStandaloneWindow: true)
        }
        .windowResizability(.contentSize)
    }
}
