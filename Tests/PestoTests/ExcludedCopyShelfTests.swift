// SPDX-License-Identifier: MIT
import AppKit
import Foundation
import PestoCore
import Testing
@testable import Pesto

extension HostedGlobals {
    @Suite("Excluded-copy shelf capsule and status menu integration", .serialized)
    @MainActor
    struct ExcludedCopyShelfTests {
        @Test("ShelfBottomSlot shows excludedCopy below undo/shareCover and hides when locked, covered, or selecting")
        func whenChoosingBottomSlot_thenExcludedCopyRespectsPriorityAndPrivacy() {
            #expect(ShelfBottomSlot.choose(.init(hasExcludedCopy: true)) == .excludedCopy)
            #expect(ShelfBottomSlot.choose(.init(offersUndo: true, hasExcludedCopy: true)) == .undo)
            #expect(ShelfBottomSlot.choose(.init(hasExcludedCopy: true, isCoveredByShare: true)) == .shareCover)
            #expect(ShelfBottomSlot.choose(.init(hasExcludedCopy: true, hasSuggestion: true)) == .excludedCopy)

            #expect(ShelfBottomSlot.choose(.init(hasExcludedCopy: true, isLocked: true)) == nil)
            #expect(ShelfBottomSlot.choose(.init(hasExcludedCopy: true, isPaused: true)) == nil)
            #expect(ShelfBottomSlot.choose(.init(hasExcludedCopy: true, isCovered: true)) == nil)
            #expect(ShelfBottomSlot.choose(.init(hasExcludedCopy: true, isSelectionBarVisible: true)) == nil)
            #expect(ShelfBottomSlot.choose(.init(hasExcludedCopy: true, offersImport: true)) == nil)
            #expect(ShelfBottomSlot.choose(.init(hasExcludedCopy: true, isShelfVisible: false)) == nil)
        }

        @Test("AppState clears excludedCopyNotice on clipWasStored, lockHistory, moved changeCount, and expiry")
        func whenNoticeAgesOrStateResets_thenActiveExcludedCopyNoticeClears() {
            let previousLockEnabled = AppDefaults.store.value(for: Setting.biometricLockEnabled)
            AppDefaults.store.set(true, for: Setting.biometricLockEnabled)
            defer { AppDefaults.store.set(previousLockEnabled, for: Setting.biometricLockEnabled) }

            let state = AppState()
            let now = Date.now
            state.lastBiometricUnlock = now
            let notice = ExcludedCopyNotice(
                bundleID: "com.1password.1password",
                appName: "1Password",
                changeCount: 42,
                droppedAt: now
            )
            state.excludedCopyNotice = notice

            #expect(state.activeExcludedCopyNotice(changeCount: 42, now: now.addingTimeInterval(30)) == notice)
            #expect(state.activeExcludedCopyNotice(changeCount: 43, now: now.addingTimeInterval(1)) == nil)
            #expect(state.activeExcludedCopyNotice(
                changeCount: 42, now: now.addingTimeInterval(ExcludedCopyNotice.lifetime + 1)
            ) == nil)

            state.clipWasStored()
            #expect(state.excludedCopyNotice == nil)

            state.excludedCopyNotice = notice
            state.lockHistory()
            #expect(state.excludedCopyNotice == nil)

            // Shared monotonic sequence: Dismiss + Lock + clipWasStored never blocks future watcher notices,
            // while an out-of-order older sequence IS rejected.
            let staleSeq = state.nextExcludedCopySequence()
            state.dismissExcludedCopyNotice()
            state.lockHistory()
            state.isHistoryLocked = false
            state.clipWasStored()
            state.setExcludedCopyNotice(notice, sequence: staleSeq)
            #expect(state.excludedCopyNotice == nil)

            let freshSeq = state.nextExcludedCopySequence()
            state.setExcludedCopyNotice(notice, sequence: freshSeq)
            #expect(state.excludedCopyNotice == notice)
        }

        @Test("Status menu shows Keep This Clip only when unlocked, unpaused, uncovered, and notice is current")
        func whenStatusMenuUpdates_thenKeepThisClipRespectsLockCoverAndPause() {
            let delegate = AppDelegate()
            let currentChangeCount = AppPasteboard.reader.changeCount
            delegate.appState.excludedCopyNotice = ExcludedCopyNotice(
                bundleID: "com.1password.1password",
                appName: "1Password",
                changeCount: currentChangeCount,
                droppedAt: .now
            )

            let openMenu = NSMenu()
            delegate.updateStatusMenu(openMenu, checksPasteboardAccess: false)
            #expect(openMenu.items.contains { $0.title == "Keep This Clip" })

            delegate.appState.isCapturingPaused = true
            let pausedMenu = NSMenu()
            delegate.updateStatusMenu(pausedMenu, checksPasteboardAccess: false)
            #expect(!pausedMenu.items.contains { $0.title == "Keep This Clip" })

            delegate.appState.isCapturingPaused = false
            delegate.appState.isContentHiddenManually = true
            let coveredMenu = NSMenu()
            delegate.updateStatusMenu(coveredMenu, checksPasteboardAccess: false)
            #expect(!coveredMenu.items.contains { $0.title == "Keep This Clip" })

            delegate.appState.isContentHiddenManually = false
            delegate.appState.isHistoryLocked = true
            let lockedMenu = NSMenu()
            delegate.updateStatusMenu(lockedMenu, checksPasteboardAccess: false)
            #expect(!lockedMenu.items.contains { $0.title == "Keep This Clip" })
        }
    }
}
