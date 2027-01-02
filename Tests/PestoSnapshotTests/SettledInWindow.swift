// SPDX-License-Identifier: MIT
import AppKit
import SwiftUI

/// A scroll view takes its content margins as a scroll offset only once it is in a window: drawn without one, the
/// command bar's chips stand a margin too far left, which the app never shows. The picture itself is taken outside the
/// window again, because a window that is not the active one draws its buttons gray.
@MainActor
func settledInWindow(_ controller: NSViewController, size: CGSize, _ body: () -> Void) {
    let window = NSWindow(
        contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size),
        styleMask: .borderless, backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    window.appearance = controller.view.appearance
    window.contentView = controller.view
    window.setContentSize(size)
    window.orderBack(nil)
    window.layoutIfNeeded()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
    window.contentView = nil
    window.close()
    body()
}
