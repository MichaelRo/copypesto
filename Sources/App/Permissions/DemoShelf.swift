// SPDX-License-Identifier: MIT

/// What the welcome's demo shows. It plays by itself once; from the first click or key the clips are the person's to
/// try, and the rest of the animation is dropped.
struct DemoShelf: Equatable {
    enum Frame: Int, Comparable {
        case writing, keys, shelf, picking, landed

        static func < (lhs: Frame, rhs: Frame) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    private(set) var frame: Frame
    private(set) var selected = 0
    private(set) var landed = 0
    /// Counts what the person pasted, so the same clip twice is seen to land twice.
    private(set) var pastes = 0
    private(set) var isTheirs = false
    let clips: Int

    init(clips: Int, frame: Frame = .writing) {
        self.clips = clips
        self.frame = frame
    }

    var isShelfUp: Bool {
        frame >= .shelf
    }

    var invites: Bool {
        frame == .landed && pastes == 0
    }

    mutating func play(_ next: Frame) {
        guard !isTheirs else { return }
        frame = next
    }

    mutating func select(_ clip: Int) {
        guard isShelfUp, (0..<clips).contains(clip) else { return }
        isTheirs = true
        selected = clip
        if frame == .picking { frame = .shelf }
    }

    mutating func move(by step: Int) {
        select(min(max(selected + step, 0), clips - 1))
    }

    mutating func paste(_ clip: Int) {
        guard isShelfUp, (0..<clips).contains(clip) else { return }
        select(clip)
        landed = clip
        pastes += 1
        frame = .landed
    }
}
