// SPDX-License-Identifier: MIT
import AppKit
import Foundation
import os
import PestoCore
@preconcurrency import Quartz

/// Treat as Secret and Not a Secret from a shelf card (ADR 0003). Not a Secret shows text the scan hid, so it asks
/// for Touch ID or the password like Show does; both offer Undo and redraw the card once the change reaches it.
extension AppState {
    private static let secretChoiceLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "SecretChoice")

    private static var stillSecretMessage: String {
        String(localized: "This clip is a temporary password-manager copy, so Pesto keeps it hidden.")
    }

    func treatAsSecret(_ id: UUID) {
        Task {
            if let refusal = await applySecretChoice(.treatAsSecret, to: id) { showUserMessage(refusal) }
        }
    }

    /// Treat as Secret on a selection: one save and one Undo step for all of it.
    func treatAsSecret(ids: [UUID]) {
        guard ids.count > 1 else {
            if let id = ids.first { treatAsSecret(id) }
            return
        }
        Task {
            guard let service = storageService, !isHistoryLockedNow() else { return }
            let mark = service.undoHistory.recordedCount
            let before = shownContentHashes(of: ids.flatMap(clipsHoldingTheTextOf))
            do {
                guard try await service.treatAsSecret(ids: ids) > 0 else { return }
            } catch {
                Self.secretChoiceLogger.error("A secret choice failed: \(error.localizedDescription, privacy: .public)")
                showUserMessage(String(localized: "Couldn\u{2019}t change the clips"))
                return
            }
            dismissQuickLookIfOpen()
            offerUndo(since: mark)
            await redrawWhenTextArrives(changedFrom: before)
        }
    }

    func showAsNotSecret(_ id: UUID, surface: SecretConfirmationSurface = .shelf) {
        Task {
            if let refusal = await showAsNotSecret(id, surface: surface) { showUserMessage(refusal) }
        }
    }

    func showAsNotSecret(_ id: UUID, inShelf: Bool) async -> String? {
        await showAsNotSecret(id, surface: inShelf ? .shelf : .clipWindow)
    }

    /// Not a Secret, asked for after Touch ID or the password: in the shelf when asked from it, in the system's dialog
    /// when asked from the Clip window, which sits above the shelf. Hard-matcher detections ask for an explicit warning
    /// confirmation first — in-shelf for the shelf and floating window, or as a window sheet for Clip Details
    /// (ADR 0003).
    func showAsNotSecret(_ id: UUID, surface: SecretConfirmationSurface) async -> String? {
        guard !isHistoryLockedNow() else { return nil }
        var confirmedHardMatch = false
        if let service = storageService, let policy = try? await service.notASecretPolicy(id: id) {
            switch policy {
            case .allow:
                break
            case .confirmHardMatch:
                guard await confirmHardSecret(clipID: id, surface: surface) else { return nil }
                confirmedHardMatch = true
            case let .refuse(outcome):
                return outcome == .stillSecret ? Self.stillSecretMessage : nil
            }
        }
        guard !isHistoryLockedNow() else { return nil }
        let reason = String(localized: "Show a clip that is hidden on the shelf")
        guard await authenticateInShelf(
            reason: reason, inShelf: surface == .shelf, requireFresh: confirmedHardMatch
        ) else { return nil }
        return await applySecretChoice(.notASecret, to: id, confirmedHardMatch: confirmedHardMatch)
    }

    func confirmHardSecret(clipID: UUID, surface: SecretConfirmationSurface) async -> Bool {
        if let override = confirmHardSecretOverride { return override(surface != .clipWindow) }
        guard !isHistoryLockedNow() else { return false }
        switch surface {
        case .shelf, .pinnedWindow:
            let surfaceVisible = surface == .shelf ? isOverlayVisible : isPinnedWindowVisible
            guard surfaceVisible, hardSecretConfirmationContinuation == nil else { return false }
            return await withCheckedContinuation { continuation in
                hardSecretConfirmationContinuation = continuation
                shelfHardSecretConfirmation = HardSecretConfirmation(clipID: clipID, surface: surface)
            }
        case .clipWindow:
            let targetWindow = clipWindow?() ?? (clipWindow == nil ? NSApp.keyWindow : nil)
            guard let window = targetWindow, window.isVisible, window.attachedSheet == nil else { return false }
            return await withSystemAuthenticationDialog {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = String(localized: "Show this clip?")
                alert.informativeText = String(
                    localized: """
                    Pesto detected a card number, key, token, or password hash in this clip. \
                    Showing it unmasks only this clip on this Mac. Future copies stay hidden.
                    """
                )
                // Cancel is the default button on standard window sheets; Show Anyway is destructive.
                let cancel = alert.addButton(withTitle: String(localized: "Cancel"))
                cancel.keyEquivalent = "\u{1b}"
                let showAnyway = alert.addButton(withTitle: String(localized: "Show Anyway"))
                showAnyway.hasDestructiveAction = true
                let response = await withCheckedContinuation { continuation in
                    alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
                }
                return response == .alertSecondButtonReturn
            }
        }
    }

    func finishHardSecretConfirmation(confirmed: Bool) {
        guard let continuation = hardSecretConfirmationContinuation else {
            shelfHardSecretConfirmation = nil
            return
        }
        hardSecretConfirmationContinuation = nil
        shelfHardSecretConfirmation = nil
        continuation.resume(returning: confirmed)
    }

    func cancelHardSecretConfirmation(for surface: SecretConfirmationSurface? = nil) {
        guard let active = shelfHardSecretConfirmation else { return }
        if let surface, active.surface != surface { return }
        finishHardSecretConfirmation(confirmed: false)
    }

    private func dismissQuickLookIfOpen() {
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible {
            QLPreviewPanel.shared().orderOut(nil)
        }
        QuickLookPreviewController.sweepStaleTempFiles()
    }

    private func applySecretChoice(
        _ choice: SecretChoice, to id: UUID, confirmedHardMatch: Bool = false
    ) async
    -> String? {
        guard let service = storageService, !isHistoryLockedNow() else { return nil }
        let mark = service.undoHistory.recordedCount
        let before = shownContentHashes(of: clipsHoldingTheTextOf(id))
        let outcome: SecretChoiceOutcome
        do {
            outcome = switch choice {
            case .treatAsSecret: try await service.treatAsSecret(id: id)
            case .notASecret: try await service.showAsNotSecret(id: id, confirmedHardMatch: confirmedHardMatch)
            }
        } catch {
            Self.secretChoiceLogger.error("A secret choice failed: \(error.localizedDescription, privacy: .public)")
            return String(localized: "Couldn\u{2019}t change the clip")
        }
        switch outcome {
        case .saved:
            if choice == .treatAsSecret { dismissQuickLookIfOpen() }
            offerUndo(since: mark)
            await redrawWhenTextArrives(changedFrom: before)
            return nil
        case .stillSecret:
            return Self.stillSecretMessage
        case .unchanged, .notText, .missing:
            return nil
        }
    }

    /// A choice changes every clip that holds the same text (ADR 0016), so each of their cards is redrawn.
    private func clipsHoldingTheTextOf(_ id: UUID) -> [UUID] {
        historyStore?.catchUpIfNeeded()
        guard let historyStore, let hash = historyStore.item(for: id)?.contentHash else { return [id] }
        return historyStore.items.filter { $0.contentHash == hash }.map(\.id)
    }
}
