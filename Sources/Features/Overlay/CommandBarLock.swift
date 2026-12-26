// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The command bar over a locked history, on the shelf and in the floating window alike: its chips name apps and
/// collections, so it is smeared like the cards, takes no click, drop or key, and VoiceOver skips it (ADR 0003).
struct CommandBarLock: ViewModifier {
    let isLocked: Bool

    func body(content: Content) -> some View {
        content
            .disabled(isLocked)
            .allowsHitTesting(!isLocked)
            .accessibilityHidden(isLocked)
            .blur(radius: isLocked ? ShelfLockCover.blurRadius : 0)
    }
}

extension View {
    func commandBarLocked(_ isLocked: Bool) -> some View {
        modifier(CommandBarLock(isLocked: isLocked))
    }
}
