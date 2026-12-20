// SPDX-License-Identifier: MIT
import Foundation

/// The person's own say on whether a clip is a secret (ADR 0003): Treat as Secret hides an unmasked text, code, or
/// picture clip; Not a Secret unmasks a hidden clip behind authentication (with an explicit confirmation for hard
/// matches, never relaxing global matchers, and excluding temporary password-manager `credential` copies).
public enum SecretChoice: Sendable, Equatable {
    case treatAsSecret
    case notASecret

    /// What Not a Secret requires before authenticating and unmasking this clip.
    public enum NotASecretPolicy: Sendable, Equatable {
        case allow
        case confirmHardMatch
        case refuse(SecretChoiceOutcome)
    }

    public static func offered(for item: ClipboardItem) -> SecretChoice? {
        guard !item.isKeptConcealedCopy else { return nil }
        return offered(type: item.type, sensitivityRaw: item.sensitivityRaw, analysisPending: item.analysisPending)
    }

    public static func offered(type: ClipboardType, sensitivityRaw: String?, analysisPending: Bool) -> SecretChoice? {
        guard type == .text || type == .code || type == .image, !analysisPending else { return nil }
        guard let sensitivityRaw else { return .treatAsSecret }
        return SensitivityCategory(rawValue: sensitivityRaw)?.canBeOverriddenPerClip == true ? .notASecret : nil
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
