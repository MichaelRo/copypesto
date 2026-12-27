// SPDX-License-Identifier: MIT
import Foundation

/// Shared monospaced secret-mask formatting and kind-aware icon selection for Mac and iOS cards (C11).
/// Operates strictly on already-masked preview strings (`sensitivityMaskedPreview`) — never reads plaintext.
public enum SecretMaskFormatter {
    /// Compact card-number mask preserving only the last four digits when a card column is narrow (`•••• 4242`).
    public static func shortCardMask(_ mask: String) -> String {
        let digits = mask.filter(\.isNumber)
        let suffix = digits.suffix(4)
        return suffix.isEmpty ? "\u{2022}\u{2022}\u{2022}\u{2022}" : "\u{2022}\u{2022}\u{2022}\u{2022} \(suffix)"
    }

    /// Kind-aware SF Symbol for a masked secret card (all verified on macOS & iOS).
    public static func symbolName(for category: SensitivityCategory?) -> String {
        switch category {
        case .creditCard: "creditcard"
        case .apiKey, .oauthToken, .privateKey, .password, .credential: "key.fill"
        case .jwt: "curlybraces"
        case .ssn: "person.text.rectangle"
        case .markedSecret, nil: "lock.fill"
        }
    }
}
