// SPDX-License-Identifier: MIT
import Foundation
import os
import PestoCore

/// Treat as Secret and Not a Secret from a card's menu (ADR 0003). Not a Secret shows text the scan hid, so it asks
/// for Face ID or the passcode like Show does; both offer Undo and redraw the card once the change reaches it.
extension MobileAppState {
    private static let secretChoiceLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "SecretChoice")

    private static var stillSecretMessage: String {
        String(localized: "This clip is a temporary password-manager copy, so Pesto keeps it hidden.")
    }

    func treatAsSecret(_ item: ClipboardItem) async {
        secretReveal.hide(item.id)
        CardMedia.clearAnimationCache()
        await applySecretChoice(.treatAsSecret, to: item)
    }

    /// Treat as Secret on a selection: one save and one Undo step for all of it.
    func treatAsSecret(ids: [UUID]) async {
        guard let service = storageService, !isHistoryLockedNow(), !ids.isEmpty else { return }
        for id in ids {
            secretReveal.hide(id)
        }
        CardMedia.clearAnimationCache()
        let mark = service.undoHistory.recordedCount
        let chosen = Set(ids)
        let hashes = Set(
            historyStore?.items
                .filter { chosen.contains($0.id) && SecretChoice.offered(for: $0) == .treatAsSecret }
                .map(\.contentHash) ?? []
        )
        let before = (historyStore?.items.filter {
            hashes.contains($0.contentHash) && SecretChoice.offered(for: $0) == .treatAsSecret
        } ?? []).map { ($0, TextArrival.drawnKey(of: $0)) }
        do {
            guard try await service.treatAsSecret(ids: ids) > 0 else { return }
            let hiddenIDs = Set(before.map(\.0.id)).union(ids)
            for id in hiddenIDs {
                ThumbnailCache.shared.remove(for: id)
            }
            removeClipsFromQuickInsert(ids: hiddenIDs)
            narrowWidget(removingClipIDs: hiddenIDs)
            await drawAgain(before)
            offerUndo(since: mark)
        } catch {
            Self.secretChoiceLogger.error("A secret choice failed: \(error.localizedDescription, privacy: .public)")
            tell(String(localized: "Couldn\u{2019}t change the clips."), isProblem: true)
        }
    }

    func showAsNotSecret(_ item: ClipboardItem) async {
        if let service = storageService, let policy = try? await service.notASecretPolicy(id: item.id) {
            switch policy {
            case .allow:
                break
            case .confirmHardMatch:
                pendingHardSecretOverrideID = item.id
                return
            case let .refuse(outcome):
                if outcome == .stillSecret { tell(Self.stillSecretMessage, isProblem: true) }
                return
            }
        }
        guard await secretReveal.authenticate(reason: String(localized: "Show the hidden clip")) else { return }
        await applySecretChoice(.notASecret, to: item)
    }

    func confirmHardSecretOverride(id: UUID) async {
        pendingHardSecretOverrideID = nil
        guard let item = historyStore?.item(for: id) else { return }
        guard await secretReveal.authenticate(
            reason: String(localized: "Show the hidden clip"), requireFresh: true
        ) else { return }
        await applySecretChoice(.notASecret, to: item, confirmedHardMatch: true)
    }

    /// Retroactively covers existing links and deferred-GIF clips matching a newly added site rule (UX 26, ADR 0003).
    func coverExistingClips(matchingSite site: String) async {
        guard let service = storageService, !isHistoryLockedNow() else { return }
        do {
            let coveredIDs = try await service.coverExistingClips(matchingSite: site)
            if !coveredIDs.isEmpty {
                for id in coveredIDs {
                    secretReveal.hideNSFW(id)
                    ThumbnailCache.shared.remove(for: id)
                }
                CardMedia.clearAnimationCache()
                let coveredSet = Set(coveredIDs)
                removeClipsFromQuickInsert(ids: coveredSet)
                narrowWidget(removingClipIDs: coveredSet)
            }
        } catch {
            Self.secretChoiceLogger.error(
                "Covering existing site clips failed: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    private func applySecretChoice(
        _ choice: SecretChoice, to item: ClipboardItem, confirmedHardMatch: Bool = false
    ) async {
        guard let service = storageService, !isHistoryLockedNow() else { return }
        let mark = service.undoHistory.recordedCount
        let candidates = historyStore?.items.filter { $0.contentHash == item.contentHash } ?? [item]
        let twins = candidates.filter { SecretChoice.offered(for: $0) == choice }
        let before = twins.map { ($0, TextArrival.drawnKey(of: $0)) }
        do {
            let outcome = switch choice {
            case .treatAsSecret: try await service.treatAsSecret(id: item.id)
            case .notASecret: try await service.showAsNotSecret(id: item.id, confirmedHardMatch: confirmedHardMatch)
            }
            switch outcome {
            case .saved:
                if choice == .treatAsSecret {
                    let hiddenIDs = Set(before.map(\.0.id)).union([item.id])
                    for id in hiddenIDs {
                        ThumbnailCache.shared.remove(for: id)
                    }
                    removeClipsFromQuickInsert(ids: hiddenIDs)
                    narrowWidget(removingClipIDs: hiddenIDs)
                }
                await drawAgain(before)
                offerUndo(since: mark)
            case .stillSecret:
                tell(Self.stillSecretMessage, isProblem: true)
            case .unchanged, .notText, .missing:
                break
            }
        } catch {
            Self.secretChoiceLogger.error("A secret choice failed: \(error.localizedDescription, privacy: .public)")
            tell(String(localized: "Couldn\u{2019}t change the clip."), isProblem: true)
        }
    }
}
