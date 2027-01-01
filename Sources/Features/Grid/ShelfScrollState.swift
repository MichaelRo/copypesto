// SPDX-License-Identifier: MIT
import Foundation
import Observation
import PestoCore

struct ShelfScrollRequest: Equatable {
    let id: UUID
    let animated: Bool
    let token = UUID()
}

/// What every card on the shelf needs to know that is not about the card itself: whether the shelf is scrolling,
/// whether
/// the pointer has moved since it opened, the animated-image setting and whether a menu is open. It is its own object
/// so that one of these changing updates only the cards that read it, not the whole grid view and every card with it,
/// and so each card does not hold its own notification subscriptions.
@MainActor
@Observable
final class ShelfScrollState {
    struct HoverListener {
        let token: UUID
        let onHoverArmedChanged: @MainActor (Bool) -> Void
        let onMenuOpened: @MainActor () -> Void
        let onScrollingChanged: @MainActor () -> Void
    }

    /// Direct O(1) notification channel for the 0–2 cards currently hovered or showing a detail popover, so the
    /// remaining 14+ visible cards never attach SwiftUI `.onChange` observers to `isScrolling`, `pointerHasMoved`, or
    /// `menuOpenings` (P0-5).
    @ObservationIgnored private var hoverListeners: [UUID: HoverListener] = [:]
    /// Process-wide monotonic sequence for ordered `MacScrollDecodeLimiter` updates across window recreation.
    private static var scrollSequence: UInt64 = 0

    var isScrolling = false {
        didSet {
            guard isScrolling != oldValue else { return }
            let listeners = Array(hoverListeners.values)
            for listener in listeners {
                listener.onScrollingChanged()
            }
        }
    }

    var pointerHasMoved = false {
        didSet {
            guard pointerHasMoved != oldValue else { return }
            let listeners = Array(hoverListeners.values)
            for listener in listeners {
                listener.onHoverArmedChanged(pointerHasMoved)
            }
        }
    }

    var autoPlayAllowed = AnimatedImageSettings.autoPlayAllowed
    private(set) var menuOpenings = 0

    func nextScrollSequence() -> UInt64 {
        Self.scrollSequence &+= 1
        return Self.scrollSequence
    }

    func registerHoverListener(id: UUID, _ listener: HoverListener) {
        hoverListeners[id] = listener
    }

    func unregisterHoverListener(id: UUID, token: UUID) {
        if hoverListeners[id]?.token == token {
            hoverListeners.removeValue(forKey: id)
        }
    }

    func clearHoverListeners() {
        hoverListeners.removeAll()
    }

    func menuOpened() {
        menuOpenings += 1
        let listeners = Array(hoverListeners.values)
        for listener in listeners {
            listener.onMenuOpened()
        }
    }

    func refreshAutoPlay() {
        let allowed = AnimatedImageSettings.autoPlayAllowed
        if autoPlayAllowed != allowed { autoPlayAllowed = allowed }
    }
}

/// Settings hoisted out of per-card `@AppStorage` subscriptions so 15–30 realized cards share one `GridView` observer.
struct CardSettings: Equatable {
    var cardSizeRaw: String
    var cardWidth: Int
    var nsfwModeRaw: String
    var linkPreviews: Bool

    @MainActor
    static func current() -> Self {
        Self(
            cardSizeRaw: AppDefaults.store.value(for: Setting.cardSize),
            cardWidth: AppDefaults.store.value(for: Setting.cardWidth),
            nsfwModeRaw: AppDefaults.store.value(for: Setting.nsfwMode),
            linkPreviews: AppDefaults.store.value(for: Setting.linkPreviews)
        )
    }
}
