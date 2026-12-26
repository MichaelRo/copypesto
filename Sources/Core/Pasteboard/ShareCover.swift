// SPDX-License-Identifier: MIT
/// One reason to believe the screen is shared.
enum ShareSignal: Hashable {
    case mirroredDisplay
    case app(String)
    case browser(pid: Int32, bundleID: String)
}

/// Whether clips are covered for a share. A browser's sharing bar can be hidden while the share goes on, so a bar once
/// seen counts until that browser quits or the person says the share ended; a mirrored display or a sharing app counts
/// only while it is there. What the person ended stays ended until the signal goes away: seen again, it covers again.
struct ShareCover: Equatable {
    private var seen: Set<ShareSignal> = []
    private var ended: Set<ShareSignal> = []

    var isCovering: Bool {
        !seen.subtracting(ended).isEmpty
    }

    mutating func update(present: Set<ShareSignal>, isRunning: (ShareSignal) -> Bool) {
        let hiddenBars = seen.subtracting(ended).subtracting(present).filter { signal in
            guard case .browser = signal else { return false }
            return isRunning(signal)
        }
        seen = present.union(hiddenBars)
        ended.formIntersection(present)
    }

    mutating func personEndedShare() {
        ended = seen
    }
}
