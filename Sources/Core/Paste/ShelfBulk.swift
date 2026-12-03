// SPDX-License-Identifier: MIT
import Foundation

/// Which clips a card's menu action acts on, and what a bulk action does with them. A card that is part of a
/// selection of several acts for the whole selection; any other card acts alone. Delete, Mark, Pin, Mark as Sensitive
/// and Move to Collection all ask here, on the Mac shelf and in the iOS selection bar.
public enum ShelfBulk {
    public static func targets(selection: [UUID], requestedFor card: UUID) -> [UUID] {
        selection.count > 1 && selection.contains(card) ? selection : [card]
    }

    /// Pin pins every clip unless all are pinned already, which unpins them.
    public static func shouldPin(isPinned: [Bool]) -> Bool {
        isPinned.contains(false)
    }

    public struct SensitivityCandidate: Equatable, Sendable {
        public var id: UUID
        public var type: ClipboardType
        public var isNSFW: Bool
        public var isHiddenSecret: Bool
        public var isCovered: Bool
        public var isConcealed: Bool

        public init(
            id: UUID, type: ClipboardType, isNSFW: Bool, isHiddenSecret: Bool, isCovered: Bool, isConcealed: Bool
        ) {
            self.id = id
            self.type = type
            self.isNSFW = isNSFW
            self.isHiddenSecret = isHiddenSecret
            self.isCovered = isCovered
            self.isConcealed = isConcealed
        }
    }

    public struct SensitivityPlan: Equatable, Sendable {
        public var targets: [UUID]
        /// True marks them sensitive; false marks them not sensitive (every one already was).
        public var makeSensitive: Bool
        /// Clips left alone: covered ones and hidden secrets, which are changed one at a time (Show, Not a Secret),
        /// where Touch ID is asked (ADR 0003, ADR 0090). A bulk action never reads or reveals them.
        public var skipped: Int
    }

    public static func sensitivityPlan(
        _ clips: [SensitivityCandidate], platform: CardMenuFacts.Platform
    )
    -> SensitivityPlan {
        let eligible = clips.filter {
            CardMenuModel.canMarkSensitive(
                platform: platform, type: $0.type, isHiddenSecret: $0.isHiddenSecret, isCovered: $0.isCovered,
                isConcealed: $0.isConcealed
            )
        }
        return SensitivityPlan(
            targets: eligible.map(\.id), makeSensitive: eligible.contains { !$0.isNSFW },
            skipped: clips.count - eligible.count
        )
    }
}
