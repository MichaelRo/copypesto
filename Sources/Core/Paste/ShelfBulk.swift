// SPDX-License-Identifier: MIT
import Foundation

/// Which clips a card's menu action acts on, and what a bulk action does with them. A card that is part of a
/// selection of several acts for the whole selection; any other card acts alone. Delete, Mark, Pin, Mark as Sensitive,
/// Treat as Secret and Move to Collection all ask here, on the Mac shelf and in the iOS selection bar.
public enum ShelfBulk {
    public static func targets(selection: [UUID], requestedFor card: UUID) -> [UUID] {
        selection.count > 1 && selection.contains(card) ? selection : [card]
    }

    /// Pin pins every clip unless all are pinned already, which unpins them.
    public static func shouldPin(isPinned: [Bool]) -> Bool {
        isPinned.isEmpty || isPinned.contains(false)
    }

    public struct SensitivityCandidate: Equatable, Sendable {
        public var id: UUID
        public var type: ClipboardType
        public var isNSFW: Bool
        public var isHiddenSecret: Bool
        public var isCovered: Bool
        public var isConcealed: Bool
        public var isPending: Bool

        public init(
            id: UUID, type: ClipboardType, isNSFW: Bool, isHiddenSecret: Bool, isCovered: Bool, isConcealed: Bool,
            isPending: Bool = false
        ) {
            self.id = id
            self.type = type
            self.isNSFW = isNSFW
            self.isHiddenSecret = isHiddenSecret
            self.isCovered = isCovered
            self.isConcealed = isConcealed
            self.isPending = isPending
        }
    }

    public struct SensitivityPlan: Equatable, Sendable {
        public var targets: [UUID]
        /// True marks them sensitive; false marks them not sensitive (every one already was).
        public var makeSensitive: Bool
        /// Clips left alone: covered ones and hidden secrets, which are changed one at a time (Show, Not a Secret),
        /// where Touch ID is asked (ADR 0003). A bulk action never reads or reveals them.
        public var skipped: Int
    }

    public static func sensitivityPlan(
        _ clips: [SensitivityCandidate], platform: CardMenuFacts.Platform
    )
    -> SensitivityPlan {
        let eligible = clips.filter {
            CardMenuModel.canMarkSensitive(
                platform: platform, type: $0.type, isHiddenSecret: $0.isHiddenSecret, isCovered: $0.isCovered,
                isConcealed: $0.isConcealed, isPending: $0.isPending
            )
        }
        return SensitivityPlan(
            targets: eligible.map(\.id), makeSensitive: eligible.contains { !$0.isNSFW },
            skipped: clips.count - eligible.count
        )
    }

    public struct SecretCandidate: Equatable, Sendable {
        public var id: UUID
        public var type: ClipboardType
        public var sensitivityRaw: String?
        public var analysisPending: Bool

        public init(id: UUID, type: ClipboardType, sensitivityRaw: String?, analysisPending: Bool) {
            self.id = id
            self.type = type
            self.sensitivityRaw = sensitivityRaw
            self.analysisPending = analysisPending
        }
    }

    /// Treat as Secret on a selection hides its unmasked texts. Not a Secret is never offered for several clips: it
    /// asks for Touch ID and relaxes the scan for one exact text at a time (ADR 0003).
    public static func treatAsSecretTargets(_ clips: [SecretCandidate]) -> [UUID] {
        clips.filter {
            SecretChoice.offered(type: $0.type, sensitivityRaw: $0.sensitivityRaw, analysisPending: $0.analysisPending)
                == .treatAsSecret
        }.map(\.id)
    }

    public struct RevealCandidate: Equatable, Sendable {
        public var id: UUID
        public var isSecret: Bool
        public var isSensitive: Bool
        public var isCoveredByPrivacy: Bool
        public var isCoverShown: Bool
        public var isSecretShown: Bool
        public var isSensitiveShown: Bool
        public var canAuthenticate: Bool
        public var isPending: Bool

        public init(
            id: UUID,
            isSecret: Bool,
            isSensitive: Bool,
            isCoveredByPrivacy: Bool,
            isCoverShown: Bool,
            isSecretShown: Bool,
            isSensitiveShown: Bool,
            canAuthenticate: Bool,
            isPending: Bool = false
        ) {
            self.id = id
            self.isSecret = isSecret
            self.isSensitive = isSensitive
            self.isCoveredByPrivacy = isCoveredByPrivacy
            self.isCoverShown = isCoverShown
            self.isSecretShown = isSecretShown
            self.isSensitiveShown = isSensitiveShown
            self.canAuthenticate = canAuthenticate
            self.isPending = isPending
        }
    }

    public struct RevealPlan: Equatable, Sendable {
        public var secretTargets: [UUID]
        public var sensitiveTargets: [UUID]
        public var coverTargets: [UUID]
        /// True offers "Show"; false offers "Hide".
        public var willShow: Bool
        /// True when showing at least one hidden secret (asks Touch ID / Face ID once, ADR 0003).
        public var needsAuthentication: Bool

        public var isEmpty: Bool {
            secretTargets.isEmpty && sensitiveTargets.isEmpty && coverTargets.isEmpty
        }

        public init(
            secretTargets: [UUID] = [],
            sensitiveTargets: [UUID] = [],
            coverTargets: [UUID] = [],
            willShow: Bool = true,
            needsAuthentication: Bool = false
        ) {
            self.secretTargets = secretTargets
            self.sensitiveTargets = sensitiveTargets
            self.coverTargets = coverTargets
            self.willShow = willShow
            self.needsAuthentication = needsAuthentication
        }
    }

    /// Show / Hide across a multi-clip selection (ADR 0003).
    /// Under screen-share / manual cover, the first Show lifts only the privacy cover without unmasking secrets.
    /// Otherwise, if any revealable clip is still hidden, Show reveals the hidden ones (authenticating once if any
    /// hidden secret is included); once all revealable clips are shown, Hide covers them again.
    public static func revealPlan(_ candidates: [RevealCandidate]) -> RevealPlan {
        let ready = candidates.filter { !$0.isPending }
        let coveredHidden = ready.filter { $0.isCoveredByPrivacy && !$0.isCoverShown }.map(\.id)
        if !coveredHidden.isEmpty {
            return RevealPlan(
                secretTargets: [],
                sensitiveTargets: [],
                coverTargets: coveredHidden,
                willShow: true,
                needsAuthentication: false
            )
        }

        let hiddenSecrets = ready.filter { $0.isSecret && !$0.isSecretShown && $0.canAuthenticate }.map(\.id)
        let hiddenSensitive = ready.filter { $0.isSensitive && !$0.isSensitiveShown }.map(\.id)
        if !hiddenSecrets.isEmpty || !hiddenSensitive.isEmpty {
            return RevealPlan(
                secretTargets: hiddenSecrets,
                sensitiveTargets: hiddenSensitive,
                coverTargets: [],
                willShow: true,
                needsAuthentication: !hiddenSecrets.isEmpty
            )
        }

        return hidePlan(candidates)
    }

    /// Hides every shown clip, whatever else is still covered: the button on a shown card asks for this.
    public static func hidePlan(_ candidates: [RevealCandidate]) -> RevealPlan {
        let shownSecrets = candidates.filter { $0.isSecret && $0.isSecretShown }.map(\.id)
        let shownSensitive = candidates.filter { $0.isSensitive && $0.isSensitiveShown }.map(\.id)
        let shownCovers = candidates.filter { $0.isCoveredByPrivacy && $0.isCoverShown }.map(\.id)
        return RevealPlan(
            secretTargets: shownSecrets,
            sensitiveTargets: shownSensitive,
            coverTargets: shownCovers,
            willShow: false,
            needsAuthentication: false
        )
    }
}
