// SPDX-License-Identifier: MIT
import PestoCore

extension KeyboardRootView {
    /// A tap does what the person chose in Settings (return to their keyboard, or stay); a long press does the other.
    /// Inserting over a selection replaces it, as any typing does.
    func insert(_ entry: QuickInsertEntry, longPress: Bool) {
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
        guard !isScreenCaptured, pending.documentID == keys.documentID?(),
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
        let expansion = entry.insertionWithCaret(fills: fills)
        keys.insert(expansion.text)
        if let offset = expansion.charactersAfterCursor, offset > 0 {
            keys.adjustCaret?(-offset)
        }
        finishInsert(entry: entry, longPress: longPress)
    }
}
