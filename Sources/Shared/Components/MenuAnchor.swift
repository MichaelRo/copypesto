// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
import SwiftUI

/// Where a `PopUpMenuButton` opens its menu: the view behind the button.
@MainActor
final class MenuAnchor {
    weak var view: NSView?
}

/// Non-interactive anchor view: never intercepts pointer hit-tests or exposes itself to Accessibility.
private final class PassThroughAnchorView: NSView {
    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }

    override func isAccessibilityElement() -> Bool {
        false
    }
}

struct MenuAnchorView: NSViewRepresentable {
    let anchor: MenuAnchor

    func makeNSView(context _: Context) -> NSView {
        let view = PassThroughAnchorView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context _: Context) {
        anchor.view = view
    }
}
#endif
