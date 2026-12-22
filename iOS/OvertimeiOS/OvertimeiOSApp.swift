import OvertimeCore
import SwiftUI

@main
struct OvertimeiOSApp: App {
    @State private var vm = iOSViewModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var showLaunchPoster: Bool = {
        if UserDefaults.standard.object(forKey: "overtime_show_launch_poster") == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: "overtime_show_launch_poster")
    }()
    @State private var isPreviewingLaunchPoster: Bool = false

    private var isPosterOverlayActive: Bool {
        showLaunchPoster || isPreviewingLaunchPoster
    }

    var body: some Scene {
        WindowGroup {
            ZStack(alignment: .bottom) {
                TabView(selection: $vm.selectedTab) {
                    iOSCalendarView(vm: vm)
                        .tabItem {
                            Label("日历", systemImage: "calendar")
                        }
                        .tag(iOSTab.calendar)

                    iOSStatsView(vm: vm)
                        .tabItem {
                            Label("统计", systemImage: "chart.bar.xaxis")
                        }
                        .tag(iOSTab.stats)

                    iOSBatchView(vm: vm)
                        .tabItem {
                            Label("批量", systemImage: "calendar.badge.plus")
                        }
                        .tag(iOSTab.batch)

                    iOSSettingsView(vm: vm) {
                        withAnimation(.easeInOut(duration: 0.28)) {
                            isPreviewingLaunchPoster = true
                        }
                    }
                        .tabItem {
                            Label("设置", systemImage: "gearshape")
                        }
                        .tag(iOSTab.settings)
                }

                if let toast = vm.toastMessage {
                    Text(toast)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(
                            Capsule()
                                .fill(vm.toastIsError ? Color.red.opacity(0.92) : Color.black.opacity(0.84))
                        )
                        .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
                        .padding(.bottom, 64)
                        .allowsHitTesting(false)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                if isPosterOverlayActive {
                    LaunchPosterView(isPreview: isPreviewingLaunchPoster) {
                        withAnimation(.easeInOut(duration: 0.42)) {
                            showLaunchPoster = false
                            isPreviewingLaunchPoster = false
                        }
                    }
                    .zIndex(100)
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: vm.toastMessage)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    vm.refreshCurrentDayIfNeeded()
                    vm.reloadStoreFromDisk()
                    vm.syncIfStale(minIntervalSeconds: 15)
                }
            }
            .onOpenURL { url in
                if url.host?.lowercased() == "pair" {
                    _ = vm.applyPairingPayload(url.absoluteString)
                } else {
                    vm.syncIfStale(minIntervalSeconds: 5)
                }
            }
            .task {
                vm.syncIfStale(minIntervalSeconds: 5)
            }
        }
    }
}
