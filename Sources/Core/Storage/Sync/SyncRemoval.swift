// SPDX-License-Identifier: MIT
import Synchronization

/// What another device's deletions took from this history, so the next backup is judged against what is left.
public struct SyncRemoval: Equatable, Sendable {
    public let clips: Int
    public let remaining: Int
}

/// Counts the clips a pass removed as it goes, so a pass that stops halfway still says what it took.
final class SyncRemovalTally: Sendable {
    private let clips = Mutex(0)

    var total: Int {
        clips.withLock { $0 }
    }

    func add(_ removed: Int) {
        clips.withLock { $0 += removed }
    }
}
