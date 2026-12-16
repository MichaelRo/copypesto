// SPDX-License-Identifier: MIT
import Foundation

public enum SetupEvidence: Equatable, Sendable {
    case shelfFromMenuBar(Int)
    case linksCopied(Int)
    case remoteCopiesSkipped(Int)
    case unprotectedClips(Int)
    case addedByHand(Int)
    case copiedThenLeft(Int)

    var count: Int {
        switch self {
        case let .shelfFromMenuBar(count), let .linksCopied(count), let .remoteCopiesSkipped(count),
             let .unprotectedClips(count), let .addedByHand(count), let .copiedThenLeft(count): count
        }
    }
}

public enum SetupAttention: Equatable, Sendable {
    case accessibilityMissing, pasteAccessNeedsAttention, backupProblem, addCopiesBlocked
}

public enum SetupNote: Equatable, Sendable {
    case none
    case recommendedOn
    case evidence(SetupEvidence)
    case attention(SetupAttention)
}

public struct SetupRow: Equatable, Sendable {
    public let choice: SetupChoice
    public let note: SetupNote
}
