// SPDX-License-Identifier: MIT
import Foundation

/// Which collections a clip can be moved or dropped into. A smart collection fills itself from rules, so a clip is
/// never filed in one by hand.
public enum CollectionTargets {
    public static func accepts(isSmart: Bool) -> Bool {
        !isSmart
    }

    public static func accepts(_ board: Pinboard) -> Bool {
        accepts(isSmart: board.isSmart)
    }

    public static func accepting(_ boards: [Pinboard]) -> [Pinboard] {
        boards.filter(accepts)
    }
}
