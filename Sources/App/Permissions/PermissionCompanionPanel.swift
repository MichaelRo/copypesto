// SPDX-License-Identifier: MIT
import AppKit
import SwiftUI

/// Never main, and key only for someone who works from the keyboard or with VoiceOver or Switch Control: for everyone
/// else System Settings keeps the keyboard, and a first click still reaches the panel. It can be dragged out of the
/// way.
@MainActor
final class PermissionCompanionPanel: NSPanel {
    private let takesKeyboard: @MainActor () -> Bool
    private let cancel: () -> Void

    init(
        content: some View,
        takesKeyboard: @escaping @MainActor () -> Bool = PermissionCompanionPanel.isUsedFromTheKeyboard,
        onCancel: @escaping () -> Void
    ) {
        self.takesKeyboard = takesKeyboard
        cancel = onCancel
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
        isMovableByWindowBackground = true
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
        SafeHostingView.clipRoundedCorners(hosting, radius: 18)
        contentView = hosting
    }

    static func isUsedFromTheKeyboard() -> Bool {
        NSApp.isFullKeyboardAccessEnabled || AssistiveNavigation.isOn
    }

    override var canBecomeKey: Bool {
        takesKeyboard()
    }

    override func cancelOperation(_: Any?) {
        cancel()
    }

    override var canBecomeMain: Bool {
        false
    }

    func appear() {
        guard !Motion.reduceMotion else {
            orderFrontRegardless()
            invalidateShadow()
            return
        }
        alphaValue = 0
        orderFrontRegardless()
        invalidateShadow()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            animator().alphaValue = 1
        }
    }
}
