// SPDX-License-Identifier: MIT
import Foundation
import os
import PestoCore

/// Treat as Secret and Not a Secret from a card's menu (ADR 0090). Not a Secret shows text the scan hid, so it asks
/// for Face ID or the passcode like Show does; both offer Undo and redraw the card once the change reaches it.
extension MobileAppState {
    private static let secretChoiceLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "SecretChoice")

    func treatAsSecret(_ item: ClipboardItem) async {
        secretReveal.hide(item.id)
        await applySecretChoice(.treatAsSecret, to: item)
    }

    func showAsNotSecret(_ item: ClipboardItem) async {
        guard await secretReveal.authenticate(reason: String(localized: "Show the hidden clip")) else { return }
        await applySecretChoice(.notASecret, to: item)
    }

    private func applySecretChoice(_ choice: SecretChoice, to item: ClipboardItem) async {
        guard let service = storageService, !isHistoryLockedNow() else { return }
        let mark = service.undoHistory.recordedCount
        let before = TextArrival.drawnKey(of: item)
        do {
            let outcome = switch choice {
            case .treatAsSecret: try await service.treatAsSecret(id: item.id)
            case .notASecret: try await service.showAsNotSecret(id: item.id)
            }
            switch outcome {
            case .saved:
                await drawAgain(item, after: before)
                offerUndo(since: mark)
            case .stillSecret:
                tell(
                    String(localized: "This text still holds a card number, key or token, so Pesto keeps it hidden."),
                    isProblem: true
                )
            case .unchanged, .notText, .missing:
                break
            }
        } catch {
            Self.secretChoiceLogger.error("A secret choice failed: \(error.localizedDescription, privacy: .public)")
            tell(String(localized: "Couldn\u{2019}t change the clip."), isProblem: true)
        }
    }
}
