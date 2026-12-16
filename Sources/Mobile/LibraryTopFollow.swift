// SPDX-License-Identifier: MIT
import Foundation

/// `scrollPosition(id:)` keeps its card in place when cards are inserted above it, so without this a person at the
/// top of the library was pushed into older clips by every clip that arrived (a sync, a paste, a seed).
enum LibraryTopFollow {
    static func anchor(current: CardIdentity?, previousFirst: UUID?, newFirst: UUID?) -> CardIdentity? {
        guard let newFirst, newFirst != previousFirst else { return current }
        guard current == nil || current?.id == previousFirst else { return current }
        return CardIdentity(id: newFirst)
    }
}
