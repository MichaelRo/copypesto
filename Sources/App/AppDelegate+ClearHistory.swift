// SPDX-License-Identifier: MIT
import AppKit
import os
import PestoCore
import PestoCoreNetworking

extension AppDelegate {
    func setupAIResultHandlers() {
        appState.onAILoading = { [weak self] in
            self?.aiResultController.showLoading { [weak self] in
                self?.appState.cancelAIWork()
                self?.aiResultController.hide()
            }
        }
        appState.onAIResult = { [weak self] result in
            guard let self else { return }
            aiResultController.showResult(
                result,
                isCovered: { [weak self] in self?.appState.isContentCovered(screenSharingPrivacy: $0) ?? false },
                onClose: { [weak self] in
                    self?.appState.aiResult = nil
                    self?.aiResultController.hide()
                },
                onPaste: { [weak self] in self?.pasteAIResult(result) },
                onCopy: { [weak self] in self?.appState.copyAIResult(result) },
                onReadNext: { [weak self] in self?.appState.readNextAIPart() },
                onCancelPart: { [weak self] in self?.appState.cancelAIPart() },
                onCombine: { [weak self] in self?.appState.combineAIParts() }
            )
        }
        appState.onAIResultCleared = { [weak self] in self?.aiResultController.hide() }
    }

    /// Clears all non-pinned clips and any staged temporary preview or copy-as-file files, logging failures under
    /// `context`.
    func clearNonPinnedAndTempFiles(_ context: String) async {
        guard let service = storageService else { return }
        appState.cancelActiveStack?()
        await appState.libraryImport.stopAndWait()
        do {
            let ids = try await StorageWork.offMain {
                try await service.clearNonPinned(in: .all)
            }
            await AutoBackupSettings().lowerBaseline(by: ids.count, remaining: (try? service.clipCount()) ?? 0)
            await forgetClearedClips(.all)
        } catch {
            Self.logger.error("\(context, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// What was kept of the cleared clips outside the store.
    private func forgetClearedClips(_ range: ClearRange) async {
        appState.pendingImageCompanion = nil
        appState.historyStore?.dropSearchText()
        appState.dismissUndoOffer()
        appState.dismissExcludedCopyNotice()
        if range == .all { appState.clearShelfSuggestions() }
        QuickLookPreviewController.sweepStaleTempFiles()
        ColorStringDetector.clearCache()
        MetaRowPlanner.clearCache()
        AnimatedGIFClock.shared.clearFrames()
        URLMetadataFetcher.shared.purgeMemoryCache()
        await rewriteWidgetAfterClear()
    }

    /// Every way of clearing history (status menu, `pesto://clear`, AppleScript) comes through here, so
    /// nothing is deleted without the user confirming what will go.
    func requestClearHistory(_ range: ClearRange) {
        guard let service = storageService else { return }
        Task { @MainActor in
            let reason = String(localized: "clear clipboard history")
            guard await ProtectedAction.permitted(reason: reason) else { return }
            let count = await (try? service.nonPinnedCount(in: range)) ?? 0
            guard count > 0, confirmClear(count: count, range: range),
                  await ProtectedAction.permitted(reason: reason) else { return }
            do {
                appState.cancelActiveStack?()
                await appState.libraryImport.stopAndWait()
                let ids = try await StorageWork.offMain {
                    try await service.clearNonPinned(in: range, clearsSyncedDevices: true)
                }
                await AutoBackupSettings().lowerBaseline(by: ids.count, remaining: (try? service.clipCount()) ?? 0)
                await forgetClearedClips(range)
            } catch {
                Self.logger.error("Clear history failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func confirmClear(count: Int, range: ClearRange) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Clear \(count) clips?")
        alert.informativeText = [
            range.confirmationMessage, appState.syncController?.isEnabled == true ? SyncCopy.clearReachesDevices : nil
        ].compactMap(\.self).joined(separator: " ")
        // Cancel is added first so it is the default button: Return must never delete.
        let cancel = alert.addButton(withTitle: String(localized: "Cancel"))
        let clear = alert.addButton(withTitle: String(localized: "Clear"))
        clear.hasDestructiveAction = true
        cancel.setAccessibilityIdentifier(AccessibilityID.clearConfirmCancel)
        clear.setAccessibilityIdentifier(AccessibilityID.clearConfirmDelete)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        alert.window.orderFrontRegardless()
        defer { updateActivationPolicy() }
        return alert.runModal() == .alertSecondButtonReturn
    }
}
