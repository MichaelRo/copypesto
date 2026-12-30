// SPDX-License-Identifier: MIT

/// The band under the cards holds one capsule at a time, and the selection bar shares it at the trailing edge.
enum ShelfBottomSlot: Equatable {
    case undo, shareCover, excludedCopy, suggestion, announcement, clickHint

    struct Inputs {
        var offersUndo = false
        var hasExcludedCopy = false
        var hasSuggestion = false
        var hasAnnouncement = false
        var showsClickHint = false
        var offersImport = false
        var isShelfVisible = true
        var isPaused = false
        var isLocked = false
        var isCovered = false
        var isCoveredByShare = false
        var isSelectionBarVisible = false
    }

    /// Undo answers what the person just did, so it stays beside the selection bar; everything else waits for the
    /// selection to end.
    static func choose(_ inputs: Inputs) -> ShelfBottomSlot? {
        if inputs.offersUndo { return .undo }
        guard !inputs.isSelectionBarVisible else { return nil }
        if inputs.isCoveredByShare, !inputs.isLocked { return .shareCover }
        if !inputs.offersImport, !inputs.isCovered {
            if inputs.hasExcludedCopy, !inputs.isLocked, !inputs.isPaused, inputs.isShelfVisible {
                return .excludedCopy
            }
            if inputs.hasSuggestion, !inputs.isLocked { return .suggestion }
            if inputs.hasAnnouncement, inputs.isShelfVisible { return .announcement }
        }
        return inputs.showsClickHint ? .clickHint : nil
    }
}
