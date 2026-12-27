// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// Opens the New Clip / New Snippet composer window above the shelf without closing it.
@MainActor
final class NewClipWindowController {
    enum Mode: Equatable {
        case clip(collectionID: UUID?)
        case snippet
    }

    private let appState: AppState
    private let present: (NSWindow) -> Void
    private let didClose: () -> Void
    private(set) var window: NSWindow?
    private var closeObserver: (any NSObjectProtocol)?

    static let defaultSize = NSSize(width: 520, height: 420)
    static let minimumSize = NSSize(width: 420, height: 320)

    init(
        appState: AppState,
        present: @escaping (NSWindow) -> Void = { $0.makeKeyAndOrderFront(nil) },
        didClose: @escaping () -> Void = {}
    ) {
        self.appState = appState
        self.present = present
        self.didClose = didClose
    }

    func open(mode: Mode) {
        close()
        let window = makeWindow(mode: mode)
        self.window = window
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.forget() }
        }
        present(window)
    }

    func close() {
        guard let window else { return }
        window.close()
        forget()
    }

    private func forget() {
        guard window != nil else { return }
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        window = nil
        didClose()
    }

    private func makeWindow(mode: Mode) -> NSWindow {
        let window = NewClipWindow(
            contentRect: NSRect(origin: .zero, size: Self.defaultSize),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.onEscape = { [weak self] in self?.close() }
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        window.title = mode == .snippet ? String(localized: "New Snippet") : String(localized: "New Clip")
        window.contentMinSize = Self.minimumSize

        let root = NewClipRootView(mode: mode, onClose: { [weak self] in self?.close() })
            .environment(appState)
        let hosting = SafeHostingView(pesto: root)
        window.contentView = hosting
        window.setContentSize(Self.defaultSize)

        if let screen = TargetScreen.current() ?? NSScreen.main {
            let frame = screen.visibleFrame
            window.setFrameOrigin(NSPoint(
                x: frame.midX - window.frame.width / 2, y: frame.midY - window.frame.height / 2
            ))
        } else {
            window.center()
        }
        return window
    }
}

private final class NewClipWindow: NSWindow {
    var onEscape: (() -> Void)?

    override func cancelOperation(_: Any?) {
        guard attachedSheet == nil, (firstResponder as? any NSTextInputClient)?.hasMarkedText() != true else { return }
        onEscape?()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
           event.keyCode == 53,
           event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
           attachedSheet == nil,
           (firstResponder as? any NSTextInputClient)?.hasMarkedText() != true
        {
            onEscape?()
            return
        }
        super.sendEvent(event)
    }
}
