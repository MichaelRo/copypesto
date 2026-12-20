// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

extension KeyboardRootView {
    /// Gates every clip insert and picture copy against a History Lock grace deadline that passed while the keyboard
    /// stayed open (ADR 0022).
    func ensureUnlockedBeforeUse(at now: Date = .now) -> Bool {
        guard !model.lockIfExpired(at: now) else {
            closeSnippetFill()
            keys.didExpireLock?()
            keys.relayout()
            return false
        }
        return model.menu.state == .ready
    }

    func insertRecognizedText(_ text: String, for entry: QuickInsertEntry) {
        guard ensureUnlockedBeforeUse() else { return }
        keys.insert(text)
        finishInsert(entry: entry, longPress: false)
    }

    func finishInsert(entry: QuickInsertEntry, longPress: Bool) {
        if model.menu.returnsAfterInsert != longPress {
            keys.switchKeyboard()
            return
        }
        showFeedback(.inserted, for: entry.id, duration: .milliseconds(600))
    }

    func copyPicture(_ entry: QuickInsertEntry) {
        guard ensureUnlockedBeforeUse() else { return }
        let setKey = KeyboardThumbnails.shared.setKey
        let gifData: Data? = if entry.isAnimated {
            if let setKey {
                QuickInsertGIFStore.current?.open(id: entry.id, revision: entry.thumbnailRevision, key: setKey)
            } else {
                QuickInsertGIFStore.current?.open(id: entry.id, revision: entry.thumbnailRevision, keys: .shared())
            }
        } else {
            nil
        }
        let still = QuickInsertThumbStore.current?.thumbnail(for: entry, key: setKey) ?? entry.thumbnail
        guard let data = gifData ?? still else { return }
        AppPasteboard.general.setItems(
            [KeyboardPicturePaste.item(for: data)],
            options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(120)]
        )
        showFeedback(.copiedImage, for: entry.id, duration: .milliseconds(1500))
    }

    /// A tap does what the person chose in Settings (return to their keyboard, or stay); a long press does the other.
    /// Inserting over a selection replaces it, as any typing does.
    func insert(_ entry: QuickInsertEntry, longPress: Bool) {
        guard ensureUnlockedBeforeUse() else { return }
        if let plan = SnippetCopyPlan.plan(for: entry.text, isSnippet: entry.expandsOnInsert), plan.needsSheet {
            pendingSnippet = KeyboardPendingSnippet(
                entry: entry, plan: plan, longPress: longPress, documentID: keys.documentID?()
            )
            model.isFillingSnippet = true
            keys.relayout()
            return
        }
        insert(entry, longPress: longPress, fills: SnippetFills())
    }

    func finishSnippetFill(_ pending: KeyboardPendingSnippet, fills: SnippetFills) {
        closeSnippetFill()
        guard ensureUnlockedBeforeUse(), !isScreenCaptured, pending.documentID == keys.documentID?(),
              model.menu.entries(for: .all).contains(pending.entry) else { return }
        insert(pending.entry, longPress: pending.longPress, fills: fills)
    }

    func closeSnippetFill() {
        guard pendingSnippet != nil else { return }
        pendingSnippet = nil
        model.isFillingSnippet = false
        keys.relayout()
    }

    private func insert(_ entry: QuickInsertEntry, longPress: Bool, fills: SnippetFills) {
        guard ensureUnlockedBeforeUse() else { return }
        let expansion = entry.insertionWithCaret(fills: fills)
        keys.insert(expansion.text)
        if let offset = expansion.charactersAfterCursor, offset > 0 {
            keys.adjustCaret?(-offset)
        }
        finishInsert(entry: entry, longPress: longPress)
    }
}
