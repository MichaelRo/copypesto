// SPDX-License-Identifier: MIT
import Foundation

public struct ShelfSuggestionPresentation: Equatable, Sendable {
    public let suggestion: ShelfSuggestion?
    public let targetClipID: UUID?
    public let targetSlot: Int?
    public let shelfPastes: Int?
    public let isNotice: Bool
    /// Set after Keep Them or Turn On (ADR 0125): the capsule says what changed and offers Undo.
    public let turnedOn: ShelfSuggestionKind?

    public init(
        suggestion: ShelfSuggestion?,
        targetClipID: UUID? = nil,
        targetSlot: Int? = nil,
        shelfPastes: Int? = nil,
        isNotice: Bool = false,
        turnedOn: ShelfSuggestionKind? = nil
    ) {
        self.suggestion = suggestion
        self.targetClipID = targetClipID ?? suggestion?.clipID
        if case let .shortcutOffer(_, slot, _, _) = suggestion {
            self.targetSlot = slot
        } else {
            self.targetSlot = targetSlot
        }
        self.shelfPastes = shelfPastes
        self.isNotice = isNotice
        self.turnedOn = turnedOn
    }

    public static var offNotice: Self {
        Self(suggestion: nil, isNotice: true)
    }

    public static func confirming(_ kind: ShelfSuggestionKind) -> Self {
        Self(suggestion: nil, turnedOn: kind)
    }
}
