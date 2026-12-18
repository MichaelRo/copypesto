// SPDX-License-Identifier: MIT
import Foundation

/// The person's own say on whether a text is a secret (ADR 0090): Treat as Secret hides an unmasked text, Not a Secret
/// shows one the scan's heuristics masked. A card, a menu and the iOS detail all ask here which one a clip offers.
public enum SecretChoice: Sendable, Equatable {
    case treatAsSecret
    case notASecret

    public static func offered(for item: ClipboardItem) -> SecretChoice? {
        guard !item.isKeptConcealedCopy else { return nil }
        return offered(type: item.type, sensitivityRaw: item.sensitivityRaw, analysisPending: item.analysisPending)
    }

    public static func offered(type: ClipboardType, sensitivityRaw: String?, analysisPending: Bool) -> SecretChoice? {
        guard type == .text || type == .code, !analysisPending else { return nil }
        guard let sensitivityRaw else { return .treatAsSecret }
        return SensitivityCategory(rawValue: sensitivityRaw)?.canBeShownByChoice == true ? .notASecret : nil
    }
}

/// What a secret choice did.
public enum SecretChoiceOutcome: Sendable, Equatable {
    case saved
    /// Nothing to do: the clip already was what was asked.
    case unchanged
    /// Not a Secret refused: an exact matcher (a card number, a key, a token) still finds a secret in the text.
    case stillSecret
    case notText
    case missing
}
