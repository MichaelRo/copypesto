// SPDX-License-Identifier: MIT
import AppKit
import os
import PestoCore
import PestoCoreNetworking

extension AppDelegate {
    /// Clears all non-pinned clips and any staged temporary preview or copy-as-file files, logging failures under
    /// `context`.
    func clearNonPinnedAndTempFiles(_ context: String) async {
        guard let service = storageService else { return }
        appState.cancelActiveStack?()
        do {
            try await service.clearNonPinned(in: .all)
            appState.historyStore?.dropSearchText()
            appState.dismissUndoOffer()
            appState.clearShelfSuggestions()
            QuickLookPreviewController.sweepStaleTempFiles()
            URLMetadataFetcher.shared.purgeMemoryCache()
            await rewriteWidgetAfterClear()
        } catch {
            Self.logger.error("\(context, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Every way of clearing history (status menu, `pesto://clear`, AppleScript) comes through here, so
    /// nothing is deleted without the user confirming what will go.
    func requestClearHistory(_ range: ClearRange) {
        guard let service = storageService else { return }
        Task { @MainActor in
            guard await ProtectedAction.permitted(reason: String(localized: "clear clipboard history")) else { return }
            let count = await (try? service.nonPinnedCount(in: range)) ?? 0
            guard count > 0, confirmClear(count: count, range: range) else { return }
            do {
                appState.cancelActiveStack?()
                let ids = try await service.clearNonPinned(in: range)
                appState.historyStore?.dropSearchText()
                appState.dismissUndoOffer()
                QuickLookPreviewController.sweepStaleTempFiles()
                URLMetadataFetcher.shared.purgeMemoryCache()
                AutoBackupSettings().lowerBaseline(by: ids.count)
                await rewriteWidgetAfterClear()
                if range == .all {
                    appState.clearShelfSuggestions()
                }
            } catch {
                Self.logger.error("Clear history failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func confirmClear(count: Int, range: ClearRange) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Clear \(count) clips?")
        alert.informativeText = String(localized: """
        This deletes \(range.summary). Pinned clips and clips in collections are kept. It can\u{2019}t be undone.
        """)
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
