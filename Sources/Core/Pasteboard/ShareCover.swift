// SPDX-License-Identifier: MIT
import Foundation

/// One reason to believe the screen is shared.
enum ShareSignal: Hashable {
    case mirroredDisplay
    case app(String)
    case browser(pid: Int32, bundleID: String)
}

/// Whether clips are covered for a share. A browser's sharing bar can be hidden while the share goes on, so a bar once
/// seen counts until that browser quits or the person says the share ended; a mirrored display or a sharing app counts
/// only while it is there. A bar the person ended stays ended until it goes away: seen again, it covers again. An open
/// app or a mirrored display never says when the next share starts, so for those the person's word lasts only until
/// the shelf closes, and never longer than `longestExemption`.
struct ShareCover: Equatable {
    static let longestExemption: TimeInterval = 5 * 60

    private var seen: Set<ShareSignal> = []
    private var ended: Set<ShareSignal> = []
    private var endedAt: Date?

    var isCovering: Bool {
        !seen.subtracting(ended).isEmpty
    }

    mutating func update(present: Set<ShareSignal>, now: Date, isRunning: (ShareSignal) -> Bool) {
        if let endedAt, now.timeIntervalSince(endedAt) >= Self.longestExemption { shelfClosed() }
        let hiddenBars = seen.subtracting(ended).subtracting(present).filter { signal in
            guard case .browser = signal else { return false }
            return isRunning(signal)
        }
        seen = present.union(hiddenBars)
        ended.formIntersection(present)
    }

    mutating func personEndedShare(now: Date) {
        ended = seen
        endedAt = now
    }

    mutating func shelfClosed() {
        ended = ended.filter { signal in
            if case .browser = signal { true } else { false }
        }
        endedAt = nil
    }
}
