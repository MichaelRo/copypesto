// SPDX-License-Identifier: MIT
import Foundation
import os
import PestoCore

/// Treat as Secret and Not a Secret from a shelf card (ADR 0090). Not a Secret shows text the scan hid, so it asks
/// for Touch ID or the password like Show does; both offer Undo and redraw the card once the change reaches it.
extension AppState {
    private static let secretChoiceLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "SecretChoice")

    private static var stillSecretMessage: String {
        String(localized: "This text still holds a card number, key or token, so Pesto keeps it hidden.")
    }

    func treatAsSecret(_ id: UUID) {
        Task { await applySecretChoice(.treatAsSecret, to: id) }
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
            offerUndo(since: mark)
            await redrawWhenTextArrives(changedFrom: before)
        }
    }

    func showAsNotSecret(_ id: UUID) {
        Task {
            if let service = storageService, await (try? service.notASecretRefusal(id: id)) == .stillSecret {
                showUserMessage(Self.stillSecretMessage)
                return
            }
            guard await authenticateInShelf(reason: String(localized: "Show a clip that is hidden on the shelf")) else {
                return
            }
            await applySecretChoice(.notASecret, to: id)
        }
    }

    private func applySecretChoice(_ choice: SecretChoice, to id: UUID) async {
        guard let service = storageService, !isHistoryLockedNow() else { return }
        let mark = service.undoHistory.recordedCount
        let before = shownContentHashes(of: clipsHoldingTheTextOf(id))
        let outcome: SecretChoiceOutcome
        do {
            outcome = switch choice {
            case .treatAsSecret: try await service.treatAsSecret(id: id)
            case .notASecret: try await service.showAsNotSecret(id: id)
            }
        } catch {
            Self.secretChoiceLogger.error("A secret choice failed: \(error.localizedDescription, privacy: .public)")
            showUserMessage(String(localized: "Couldn\u{2019}t change the clip"))
            return
        }
        switch outcome {
        case .saved:
            offerUndo(since: mark)
            await redrawWhenTextArrives(changedFrom: before)
        case .stillSecret:
            showUserMessage(Self.stillSecretMessage)
        case .unchanged, .notText, .missing:
            break
        }
    }

    /// A choice changes every clip that holds the same text (ADR 0053), so each of their cards is redrawn.
    private func clipsHoldingTheTextOf(_ id: UUID) -> [UUID] {
        historyStore?.catchUpIfNeeded()
        guard let historyStore, let hash = historyStore.item(for: id)?.contentHash else { return [id] }
        return historyStore.items.filter { $0.contentHash == hash }.map(\.id)
    }
}
