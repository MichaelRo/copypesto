// SPDX-License-Identifier: MIT
import Foundation
import os
import PestoCore
import SwiftData

private let recoveryLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "KeyRecovery")

/// The ways out of "Pesto can’t unlock your history" (ADR 0002): try the key again, restore a backup, set up Sync, or
/// start empty. Clips that no key opens are removed only once the person confirmed, and for a restore only once the
/// backup has opened.
extension MobileAppState {
    /// A Keychain that is only unreachable may still hold the key, so nothing is ever discarded then.
    var canReplaceUnreadableHistory: Bool {
        keyRecoveryState == .keyMissingWithExistingData || keyRecoveryState == .keyDoesNotOpenHistory
    }

    @discardableResult
    func retryKeyRecovery(
        keyStartupCheck: ((ModelContext) -> KeyStartupDecision)? = nil,
        relaunchActivate: Bool = true
    )
    -> Bool {
        guard let container = historyContainer, keyRecoveryState != nil else { return false }
        let decision = evaluateKeyStartup(in: ModelContext(container), override: keyStartupCheck)
        guard decision == .ready || decision == .freshInstall else {
            keyRecoveryState = decision
            return false
        }
        startSyncFreshIfCarriedOver(after: decision)
        BlobEncryption.setMintingLocked(false)
        finishKeyRecovery(relaunchActivate: relaunchActivate)
        return true
    }

    func startEmptyAfterKeyLoss() throws {
        guard canReplaceUnreadableHistory else { return }
        try discardUnreadableHistory()
        finishKeyRecovery()
    }

    /// Restores a backup in place of the unreadable clips. The screen stays until `finishKeyRecovery`, so the person
    /// can read what came back, or try again. Nil when it failed; `unreadableWasReplaced` says whether the clips are
    /// gone by then.
    func restoreInPlaceOfUnreadable(_ preview: BackupPreview) async -> BackupRestoreSummary? {
        guard canReplaceUnreadableHistory, storeIsOnDisk, let container = historyContainer else { return nil }
        let hold = backgroundWork.hold("Restore Pesto")
        defer { hold.finish() }
        defaults.set(true, for: Setting.recoveryRestoreUnfinished)
        defer { defaults.set(false, for: Setting.recoveryRestoreUnfinished) }
        do {
            let summary = try await BackupCoordinator(container: container).restore(preview) {
                try self.discardUnreadableHistory()
                self.unreadableWasReplaced = true
            }
            noteRestored(preview)
            return summary
        } catch {
            recoveryLogger.error("Restore after key loss failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// iOS closed Pesto in the middle of that restore: the next launch has a key and opens what came back so far.
    func tellOfUnfinishedRestore() {
        guard keyRecoveryState == nil, !isHistoryLockedNow(),
              defaults.value(for: Setting.recoveryRestoreUnfinished) else { return }
        defaults.set(false, for: Setting.recoveryRestoreUnfinished)
        tell(BackupText.restoreUnfinished, isProblem: true)
    }

    func startSyncFreshIfCarriedOver(after decision: KeyStartupDecision) {
        do {
            try SyncFreshStart.beginIfCarriedOver(after: decision, marks: syncMarksURL, defaults: defaults)
        } catch {
            recoveryLogger.error("Sync did not start fresh: \(error.localizedDescription, privacy: .public)")
        }
    }

    func finishKeyRecovery(relaunchActivate: Bool = true) {
        guard let container = historyContainer, keyRecoveryState != nil else { return }
        keyRecoveryState = nil
        unreadableWasReplaced = false
        let environment = pendingBootEnvironment
        pendingBootEnvironment = nil
        finishBoot(container: container, environment: environment)
        isActivated = false
        if relaunchActivate, LaunchMode.current != .hostedTests {
            Task { await activate() }
        }
    }

    private func discardUnreadableHistory() throws {
        guard let container = historyContainer else { return }
        try SyncFreshStart.begin(marks: syncMarksURL, defaults: defaults)
        try UnreadableHistory.discard(in: ModelContext(container))
        CardMedia.clearAnimationCache()
        ItemFootLineView.clearIconCache()
        LockCachePurge.clearAll()
        LinkPreviewImageStore().deleteAll()
        RecognizedTextStore().deleteAll()
        emptyQuickInsert()
        performWidgetEmpty()
        removeShareCollections()
        BlobEncryption.setMintingLocked(false)
    }

    func evaluateKeyStartup(
        in context: ModelContext, override: ((ModelContext) -> KeyStartupDecision)?
    )
    -> KeyStartupDecision {
        if let override { return override(context) }
        #if DEBUG
        if let forced = Self.uiTestKeyLoss() { return forced }
        #endif
        guard LaunchMode.current.usesSystemIntegrations else { return .ready }
        return KeyStartupDecision.current(in: context)
    }

    #if DEBUG
    static let uiTestKeyLossBackup = AppPaths.supportDirectory.appendingPathComponent(KeyLossFixture.fileName)

    /// A UI test cannot lose the Keychain key or drive the file picker: the launch acts as if the key were gone and
    /// writes the backup that Restore from Backup then opens.
    private static func uiTestKeyLoss() -> KeyStartupDecision? {
        guard LaunchMode.current == .uiTest, RuntimeConfiguration.current.keyLossFixture else { return nil }
        do {
            try KeyLossFixture.write(to: uiTestKeyLossBackup)
        } catch {
            recoveryLogger.error("No fixture backup: \(error.localizedDescription, privacy: .public)")
        }
        return .keyMissingWithExistingData
    }
    #endif
}
