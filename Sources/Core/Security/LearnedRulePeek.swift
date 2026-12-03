// SPDX-License-Identifier: MIT
import Foundation

/// Show on a learned text rule in Settings (ADR 0093): the person proves who they are through the one
/// `AuthenticationGrace` window (ADR 0003), and only then is the live history asked for the text behind the rule's
/// keyed hash. The text is returned, never stored, and never logged.
public struct LearnedRulePeek: Sendable {
    public enum Outcome: Equatable, Sendable {
        case text(String, clipID: UUID)
        case notInHistory
        case notAuthenticated
    }

    public static let maxCharacters = 500

    private let authenticator: any UserAuthenticating
    private let grace: AuthenticationGrace
    private let lookup: @Sendable (String) async -> LearnedRuleClipText?

    /// - Parameter lookup: finds up to `maxCharacters` of the live clip with this content hash.
    public init(
        authenticator: any UserAuthenticating = UserAuthenticator.current,
        grace: AuthenticationGrace = .shared,
        lookup: @escaping @Sendable (String) async -> LearnedRuleClipText?
    ) {
        self.authenticator = authenticator
        self.grace = grace
        self.lookup = lookup
    }

    /// Whether this device can ask at all; Show is not offered when it cannot.
    public var canAuthenticate: Bool {
        authenticator.canAuthenticate()
    }

    public func show(contentHash: String) async -> Outcome {
        guard canAuthenticate, await grace.verify(
            using: authenticator, reason: "Show the text behind a learned choice"
        ) else { return .notAuthenticated }
        guard let found = await lookup(contentHash) else { return .notInHistory }
        return .text(String(found.text.prefix(Self.maxCharacters)), clipID: found.clipID)
    }
}

public extension StorageService {
    /// The peek the Settings lists use, over this store's live history.
    nonisolated func learnedRulePeek(
        authenticator: any UserAuthenticating = UserAuthenticator.current, grace: AuthenticationGrace = .shared
    )
    -> LearnedRulePeek {
        LearnedRulePeek(authenticator: authenticator, grace: grace) { [self] hash in
            try? await learnedRuleClip(
                contentHash: hash, locked: LockedCollections.current(), limit: LearnedRulePeek.maxCharacters
            )
        }
    }
}
