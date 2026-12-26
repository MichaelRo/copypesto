// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI

/// Reports the closing of the recovery window by any route, the title bar's close button included.
final class KeyRecoveryWindowCloser: NSObject, NSWindowDelegate {
    var onClose: (() -> Void)?

    func windowWillClose(_: Notification) {
        let finish = onClose
        onClose = nil
        finish?()
    }
}

extension AppDelegate {
    /// The restore sheet in a window of its own, shown from the "can't unlock your history" alert. `finished` gets true
    /// when the unreadable history was replaced by the backup. Closing the window before the backup is restored changes
    /// nothing and gets false, so the alert comes back.
    func showKeyRecoveryRestore(container: ModelContainer, context: ModelContext, finished: @escaping (Bool) -> Void) {
        var replaced = false
        let closer = KeyRecoveryWindowCloser()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
            styleMask: [.titled, .closable], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.title = String(localized: "Restore from Backup")
        window.delegate = closer
        closer.onClose = { [weak self] in
            window.delegate = nil
            window.contentView = nil
            self?.appState.keyRecoveryWindow = nil
            self?.updateActivationPolicy()
            finished(replaced)
        }
        let sheet = RestoreSheet(
            coordinator: BackupCoordinator(container: container),
            onClose: { window.close() },
            replacing: { [weak self] in
                guard !replaced else { return }
                try self?.discardUnreadableHistory(in: context)
                replaced = true
            },
            showsHeading: false
        )
        window.contentView = SafeHostingView(pesto: sheet
            .environment(appState)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                Task { @MainActor in Self.fit(window, toContentHeight: height) }
            }
        )
        window.center()
        // The window and its delegate live on `AppState` until it closes: nothing else holds them.
        appState.keyRecoveryWindow = (window, closer)
        NSApp.setActivationPolicy(.regular)
        bringToFront(window)
    }

    /// Grows and shrinks the window with its step, from the title bar down.
    private static func fit(_ window: NSWindow, toContentHeight height: CGFloat) {
        let target = window.frameRect(forContentRect: NSRect(
            x: 0, y: 0, width: 480, height: max(height, 200)
        )).size
        var frame = window.frame
        guard abs(frame.height - target.height) > 0.5 else { return }
        frame.origin.y += frame.height - target.height
        frame.size = target
        if let visible = window.screen?.visibleFrame { frame.origin.y = max(frame.origin.y, visible.minY) }
        window.setFrame(frame, display: true)
    }
}
