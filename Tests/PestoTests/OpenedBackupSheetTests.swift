// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI
import Testing
@testable import Pesto

@Suite("Which step takes a backup opened in Finder")
struct RestoreStepTests {
    @Test("a restore under way is finished first, and its result is read before another begins")
    func whenAFileIsOpened_thenOnlySafeStepsTakeIt() {
        #expect(RestoreStep.allCases.filter(\.takesOpenedFile) == [.choose, .preview, .failed])
    }
}

extension HostedGlobals {
    @Suite("A backup opened from Finder, in Settings", .serialized)
    @MainActor
    struct OpenedBackupSheetTests {
        private let file = URL(fileURLWithPath: "/tmp/Opened.pestobackup")

        private func show(_ view: some View) -> NSWindow {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 640, height: 600), styleMask: [.titled], backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.contentView = SafeHostingView(pesto: view)
            window.contentView?.layoutSubtreeIfNeeded()
            window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
            window.orderBack(nil)
            return window
        }

        private func waitUntil(_ condition: () -> Bool) async throws {
            for _ in 0..<100 where !condition() {
                try await Task.sleep(for: .milliseconds(20))
            }
        }

        private func reset() {
            AppDefaults.store.removeObject(forKey: Setting.biometricLockEnabled.name)
            AppDefaults.store.removeObject(forKey: Setting.uitestAuthenticationGranted.name)
        }

        private func pane(_ locked: LockedHistory) -> NSWindow {
            show(Form { BackupSettings() }.environment(locked.state).modelContainer(locked.container))
        }

        @Test("it opens the Restore sheet once the person is let in, and is not kept for a later visit")
        func whenLetIn_thenTheSheetOpens() async throws {
            defer { reset() }
            AppDefaults.store.set(true, for: Setting.uitestAuthenticationGranted)
            let locked = try await LockedHistory.make()
            let window = pane(locked)
            defer { window.close() }

            locked.state.pendingRestoreFile = file
            try await waitUntil { window.attachedSheet != nil }

            #expect(window.attachedSheet != nil)
            #expect(locked.state.pendingRestoreFile == nil)
        }

        @Test("a refused Touch ID opens nothing and forgets the file")
        func whenRefused_thenNothingOpens() async throws {
            defer { reset() }
            AppDefaults.store.set(false, for: Setting.uitestAuthenticationGranted)
            let locked = try await LockedHistory.make()
            let window = pane(locked)
            defer { window.close() }

            locked.state.pendingRestoreFile = file
            try await waitUntil { locked.state.pendingRestoreFile == nil }
            try await Task.sleep(for: .milliseconds(100))

            #expect(locked.state.pendingRestoreFile == nil)
            #expect(window.attachedSheet == nil)
            #expect(locked.state.isHistoryLocked)
        }

        @Test("the lost-key window fills the file in and leaves it with the app until it is restored")
        func whenTheKeyIsLost_thenTheFileStaysWithTheApp() async throws {
            defer { reset() }
            let locked = try await LockedHistory.make()
            let coordinator = BackupCoordinator(container: locked.container)
            locked.state.pendingRestoreFile = file
            let lostKey = show(
                RestoreSheet(coordinator: coordinator, onClose: {}, replacing: {}).environment(locked.state)
            )
            defer { lostKey.close() }
            try await Task.sleep(for: .milliseconds(100))
            #expect(locked.state.pendingRestoreFile == file)

            let restore = show(RestoreSheet(coordinator: coordinator, onClose: {}).environment(locked.state))
            defer { restore.close() }
            try await waitUntil { locked.state.pendingRestoreFile == nil }
            #expect(locked.state.pendingRestoreFile == nil)
        }
    }
}
