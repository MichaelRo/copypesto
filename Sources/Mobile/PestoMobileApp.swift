// SPDX-License-Identifier: MIT
import AppIntents
import PestoCore
import SwiftUI
import UIKit

@main
struct PestoMobileApp: App {
    @State private var appState: MobileAppState
    @State private var commandRouter = LibraryCommandRouter()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG || PESTO_TEST_HOOKS
        if LaunchMode.current == .uiTest {
            UIApplication.shared.isIdleTimerDisabled = true
            if !CommandLine.arguments.contains("-UITestMotion") {
                Motion.reduceMotionOverride = true
                UIView.setAnimationsEnabled(false)
            }
        }
        #endif
        let state = MobileAppState()
        _appState = State(initialValue: state)
        AppDependencyManager.shared.add(dependency: state)
        AppDependencyManager.shared.add(dependency: state as any ClipboardShortcutHandling)
        state.registerBackgroundRefresh()
    }

    var body: some Scene {
        WindowGroup {
            LibraryRootView()
                .environment(appState)
                .environment(commandRouter)
                .modifier(MobileAccent())
                .task { await appState.activate() }
                .defaultAppStorage(AppDefaults.store)
                .onOpenURL { appState.open($0) }
                .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)) { _ in
                    refreshClipboard()
                }
                .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.removedNotification)) { _ in
                    refreshClipboard()
                }
                .onReceive(
                    NotificationCenter.default
                        .publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)
                ) { _ in
                    appState.deviceDidLock()
                }
                .onReceive(
                    NotificationCenter.default
                        .publisher(for: UIApplication.didReceiveMemoryWarningNotification)
                ) { _ in
                    appState.stopSimilarityWork()
                    CardMedia.clearAnimationCache()
                    ThumbnailCache.shared.clear()
                    ThumbnailService.trimEncodedPreviews()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task { await appState.activate() }
            case .inactive:
                break
            case .background:
                appState.didLeaveForeground()
                appState.syncDidEnterBackground()
                appState.storageService?.learnedRules.waitForWrites()
            default: break
            }
        }
        .commands { LibraryCommands(router: commandRouter) }
    }

    private func refreshClipboard() {
        guard scenePhase == .active, appState.isActivated else { return }
        Task { await appState.clipboardDidBecomeActive(permitsAutomaticCapture: false) }
    }
}
