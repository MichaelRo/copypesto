// SPDX-License-Identifier: MIT
import Foundation

public enum SensitivityCategory: String, Codable, Sendable, CaseIterable {
    case creditCard = "credit_card"
    case ssn
    case jwt
    case apiKey = "api_key"
    case oauthToken = "oauth_token"
    case privateKey = "private_key"
    case password
    case credential
    /// A text the person hid with Treat as Secret (ADR 0003): no matcher found it, so its mask says nothing of it.
    case markedSecret = "marked_secret"

    /// What the scan's heuristics can have found, and what the person may therefore relax via a learned text rule
    /// (ADR 0003). The rest is found by exact shapes (Luhn, prefixes, key armour) or by a password manager.
    public var canBeShownByChoice: Bool {
        switch self {
        case .apiKey, .password, .markedSecret: true
        case .creditCard, .ssn, .jwt, .oauthToken, .privateKey, .credential: false
        }
    }

    /// Any category except temporary password-manager `credential` copies may be unmasked for a single clip (and its
    /// exact twins) on this device behind authentication (and an explicit warning confirmation for hard matchers).
    public var canBeOverriddenPerClip: Bool {
        self != .credential
    }

    /// True for hard-matcher detections that require explicit warning confirmation before per-clip unmasking and never
    /// teach a global relaxation rule.
    public var requiresOverrideConfirmation: Bool {
        !canBeShownByChoice && canBeOverriddenPerClip
    }
}

public extension SensitivityCategory {
    /// What a person types to find a hidden clip of this kind. The card shows dots, so the kind is the only thing to
    /// search.
    var searchName: String {
        switch self {
        case .creditCard: String(localized: "Card")
        case .ssn: "SSN"
        case .jwt: "JWT"
        case .apiKey: String(localized: "API key")
        case .oauthToken: String(localized: "Token") + " OAuth"
        case .privateKey: String(localized: "Private key")
        case .password: String(localized: "Password")
        case .credential: String(localized: "Credential")
        case .markedSecret: String(localized: "Secret")
        }
    }
}

public extension SensitivityCategory {
    /// The word on a hidden card's badge. A token covers API keys and personal access tokens as well as OAuth grants,
    /// so it says what a person would call it, not the protocol.
    var badgeLabel: String {
        switch self {
        case .creditCard: "Card"
        case .ssn: "SSN"
        case .jwt: "JWT"
        case .apiKey: "API Key"
        case .oauthToken: "Token"
        case .privateKey: "Private Key"
        case .password: "Password"
        case .credential: "Credential"
        case .markedSecret: "Secret"
        }
    }
}
