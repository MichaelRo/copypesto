// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// Manages the always-on-top floating clipboard panel.
///
/// Unlike the transient overlay (slide-up shelf), this panel is resizable, movable, and
/// persists across app-switch events. Items are copied to the clipboard on tap/Return;
/// no auto-paste fires. The panel position is saved to UserDefaults between sessions.
@MainActor
final class PinnedWindowController: NSObject {
    private var panel: NSPanel?
    private let appState: AppState
    private var focusGeneration = 0
    private var windowLevelObservers: [any NSObjectProtocol] = []

    init(appState: AppState) {
        self.appState = appState
    }

    isolated deinit {
        removeWindowLevelObservers()
    }

    func toggle() {
        if appState.isPinnedWindowVisible { hide() } else { show() }
    }

    func show() {
        if panel == nil { buildPanel() }
        restoreFrame()
        installWindowLevelObservers()
        updatePanelLevelForKeyWindow(NSApp.keyWindow)
        panel?.makeKeyAndOrderFront(nil)
        appState.isPinnedWindowVisible = true
        appState.checkAndApplyBiometricLock()
    }

    func hide() {
        saveFrame()
        removeWindowLevelObservers()
        panel?.orderOut(nil)
        appState.isPinnedWindowVisible = false
    }

    private func installWindowLevelObservers() {
        guard windowLevelObservers.isEmpty else { return }
        for name in [
            NSWindow.didBecomeKeyNotification,
            NSWindow.didResignKeyNotification,
            NSWindow.willCloseNotification
        ] {
            let token = NotificationCenter.default.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let closingObjectID: ObjectIdentifier? = name == NSWindow.willCloseNotification
                    ? (notification.object as AnyObject?).map(ObjectIdentifier.init)
                    : nil
                MainActor.assumeIsolated { [weak self] in
                    let activeKey: NSWindow? = if let key = NSApp.keyWindow, ObjectIdentifier(key) == closingObjectID {
                        nil
                    } else {
                        NSApp.keyWindow
                    }
                    self?.updatePanelLevelForKeyWindow(activeKey)
                }
            }
            windowLevelObservers.append(token)
        }
    }

    private func removeWindowLevelObservers() {
        for token in windowLevelObservers {
            NotificationCenter.default.removeObserver(token)
        }
        windowLevelObservers.removeAll()
    }

    /// Lowers the Floating Window beneath Pesto's own regular windows (Settings, About, Welcome) and any sheet
    /// attached to them while key so it never obscures Settings controls or dialogs.
    func updatePanelLevelForKeyWindow(_ keyWindow: NSWindow?) {
        guard let panel else { return }
        let target: NSWindow.Level = Self.shouldYield(
            toKeyWindowIdentifier: keyWindow?.identifier?.rawValue,
            sheetParentIdentifier: keyWindow?.sheetParent?.identifier?.rawValue
        )
            ? .normal
            : .floating
        if panel.level != target {
            panel.level = target
        }
    }

    static func shouldYield(toKeyWindowIdentifier identifier: String?, sheetParentIdentifier: String? = nil) -> Bool {
        guard let effective = sheetParentIdentifier ?? identifier else { return false }
        return effective == AccessibilityID.settingsWindow
            || effective == AccessibilityID.aboutWindow
            || effective == AccessibilityID.onboardingWindow
    }

    // MARK: - Private

    private func buildPanel() {
        let p = NSPanel(
            contentRect: defaultFrame(),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // .nonactivatingPanel + becomesKeyOnlyIfNeeded keep the previously focused
        // app frontmost when the user clicks the pinned panel. Without this, clicking
        // a card would activate Pesto and the auto-paste flow would have no target
        // app to restore focus to. NSPanel does still receive mouse / keyboard events.
        p.becomesKeyOnlyIfNeeded = true
        p.isReleasedWhenClosed = false
        p.isFloatingPanel = true
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        p.allowsToolTipsWhenApplicationIsInactive = true
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.minSize = NSSize(width: 600, height: 240)
        p.setAccessibilityIdentifier(AccessibilityID.pinnedPanel)
        // titleVisibility = .hidden hides the title but also leaves the panel with no accessible name.
        p.setAccessibilityLabel(String(localized: "Floating window"))
        p.delegate = self

        let root = PinnedWindowRootView()
            .environment(appState)
            .environment(\.shelfActions, appState.asShelfActions)
        let hosting = SafeHostingView(pesto: root)
        hosting.allowsFirstMouse = true
        hosting.focusRingType = .none
        // The panel's own label and the SwiftUI root's own accessibilityLabel each satisfy their
        // own level; the hosting view sits between them as its own AX node and needs a label too.
        hosting.setAccessibilityLabel(String(localized: "Floating window"))
        p.contentView = hosting
        appState.onPinnedDragEnded = { [weak self] in
            self?.retakeKeyFocus()
        }
        panel = p
    }

    /// Re-acquires key status on a `.nonactivatingPanel` after a drag ends while another app is frontmost
    /// (`Sources/Features/Overlay/CLAUDE.md`): bare `makeKeyAndOrderFront` is a no-op until AppKit resets focus.
    private func retakeKeyFocus() {
        guard appState.isPinnedWindowVisible, let panel else { return }
        focusGeneration &+= 1
        let generation = focusGeneration
        if NSWorkspace.shared.frontmostApplication == .current {
            panel.makeKeyAndOrderFront(nil)
            return
        }
        NSApp.deactivate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, focusGeneration == generation, appState.isPinnedWindowVisible else { return }
            self.panel?.makeKeyAndOrderFront(nil)
        }
    }

    private func defaultFrame() -> NSRect {
        guard let screen = TargetScreen.current() ?? NSScreen.main ?? NSScreen.screens.first else {
            return NSRect(x: 0, y: 0, width: 900, height: 320)
        }
        let width: CGFloat = 900
        let height: CGFloat = 320
        let x = (screen.frame.width - width) / 2 + screen.frame.minX
        let y = screen.visibleFrame.minY + 60
        return NSRect(x: x, y: y, width: width, height: height)
    }

    private func restoreFrame() {
        guard let panel else { return }
        let str = AppDefaults.store.value(for: Setting.pinnedWindowFrame)
        let rect = NSRectFromString(str)
        if !str.isEmpty, !rect.isEmpty,
           NSScreen.screens.contains(where: { $0.visibleFrame.intersects(rect) }),
           let fallback = TargetScreen.current() ?? NSScreen.main ?? NSScreen.screens.first
        {
            panel.setFrame(
                FloatingWindowPlacement.frame(
                    saved: rect,
                    displays: NSScreen.screens.map(\.visibleFrame),
                    target: fallback.visibleFrame
                ),
                display: false
            )
        } else {
            panel.setFrame(defaultFrame(), display: false)
        }
    }

    private func saveFrame() {
        if let frame = panel?.frame {
            AppDefaults.store.set(NSStringFromRect(frame), for: Setting.pinnedWindowFrame)
        }
    }
}

extension PinnedWindowController: NSWindowDelegate {
    func windowWillClose(_: Notification) {
        removeWindowLevelObservers()
        appState.isPinnedWindowVisible = false
        saveFrame()
    }
}
