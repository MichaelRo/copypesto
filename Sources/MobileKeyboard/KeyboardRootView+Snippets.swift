// SPDX-License-Identifier: MIT
import PestoCore

extension KeyboardRootView {
    /// A tap does what the person chose in Settings (return to their keyboard, or stay); a long press does the other.
    /// A clip picked from a search replaces the word it was found by.
    func insert(_ entry: QuickInsertEntry, longPress: Bool, matches: [QuickInsertEntry]) {
        if let plan = SnippetCopyPlan.plan(for: entry.text, isSnippet: entry.expandsOnInsert), plan.needsSheet {
            let replacement = matches.contains(entry)
                ? word.map { KeyboardWord.Query(text: $0, isSelection: model.wordIsSelection) } : nil
            pendingSnippet = KeyboardPendingSnippet(
                entry: entry, plan: plan, longPress: longPress, wordToReplace: replacement,
                documentID: keys.documentID?()
            )
            model.isFillingSnippet = true
            keys.relayout()
            return
        }
        insert(entry, longPress: longPress, matches: matches, fills: SnippetFills())
    }

    func finishSnippetFill(
        _ pending: KeyboardPendingSnippet,
        fills: SnippetFills,
        matches: [QuickInsertEntry]
    ) {
        closeSnippetFill()
        guard !isScreenCaptured, pending.documentID == keys.documentID?(),
              model.menu.entries(for: .all).contains(pending.entry) else { return }
        let current = word.map { KeyboardWord.Query(text: $0, isSelection: model.wordIsSelection) }
        let replacing = pending.wordToReplace != nil && pending.wordToReplace == current
        insert(pending.entry, longPress: pending.longPress, matches: replacing ? matches : [], fills: fills)
    }

    func closeSnippetFill() {
        guard pendingSnippet != nil else { return }
        pendingSnippet = nil
        model.isFillingSnippet = false
        keys.relayout()
    }

    private func insert(_ entry: QuickInsertEntry, longPress: Bool, matches: [QuickInsertEntry], fills: SnippetFills) {
        if let word, matches.contains(entry) {
            if !model.wordIsSelection {
                // The field is read again now: if the caret moved, or the word was already replaced, nothing is
                // deleted. A selected range is replaced by `insert(_:)` natively without extra deletes.
                let count = KeyboardWord.deletions(
                    replacing: word,
                    before: keys.contextBefore(),
                    after: keys.contextAfter()
                )
                for _ in 0..<(count ?? 0) {
                    keys.deleteBackward()
                }
            }
            model.dismissedWord = word
        }
        let expansion = entry.insertionWithCaret(fills: fills)
        keys.insert(expansion.text)
        if let offset = expansion.charactersAfterCursor, offset > 0 {
            keys.adjustCaret?(-offset)
        }
        finishInsert(entry: entry, longPress: longPress, inserted: expansion.text)
    }
}
