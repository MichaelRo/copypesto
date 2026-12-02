// SPDX-License-Identifier: MIT
import Foundation
import os
import PestoCore

/// Treat as Secret and Not a Secret from a shelf card (ADR 0090). Not a Secret shows text the scan hid, so it asks
/// for Touch ID or the password like Show does; both offer Undo and redraw the card once the change reaches it.
extension AppState {
    private static let secretChoiceLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "SecretChoice")

    func treatAsSecret(_ id: UUID) {
        Task { await applySecretChoice(.treatAsSecret, to: id) }
    }

    func showAsNotSecret(_ id: UUID) {
        Task {
            guard await authenticateInShelf(reason: String(localized: "Show a clip that is hidden on the shelf")) else {
                return
            }
            await applySecretChoice(.notASecret, to: id)
        }
    }

    private func applySecretChoice(_ choice: SecretChoice, to id: UUID) async {
        guard let service = storageService, !isHistoryLockedNow() else { return }
        let mark = service.undoHistory.recordedCount
        let before = shownContentHashes(of: [id])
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
            showUserMessage(String(
                localized: "This text still holds a card number, key or token, so Pesto keeps it hidden."
            ))
        case .unchanged, .notText, .missing:
            break
        }
    }
}
