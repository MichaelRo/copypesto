// SPDX-License-Identifier: MIT
import AppKit
import SwiftUI

/// Never key and never main: System Settings keeps the keyboard, and a first click still reaches the panel.
@MainActor
final class PermissionCompanionPanel: NSPanel {
    init(content: some View) {
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: PermissionCompanionView.width, height: 300),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
        )
        isReleasedWhenClosed = false
        isFloatingPanel = true
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        title = String(localized: "Turn On Auto-Paste")
        identifier = NSUserInterfaceItemIdentifier(AccessibilityID.permissionCompanion)
        setAccessibilityRole(.window)
        setAccessibilitySubrole(.floatingWindow)
        setAccessibilityLabel(String(localized: "Turn on auto-paste"))
        let hosting = SafeHostingView(pesto: content)
        hosting.allowsFirstMouse = true
        contentView = hosting
    }

    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }

    func appear() {
        guard !Motion.reduceMotion else { return orderFrontRegardless() }
        alphaValue = 0
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            animator().alphaValue = 1
        }
    }
}
