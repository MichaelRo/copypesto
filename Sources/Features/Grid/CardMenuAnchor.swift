// SPDX-License-Identifier: MIT
import AppKit
import os
import PestoCore
import SwiftUI

/// Opens a card's native `NSMenu` directly from the keyboard (`⌘K`) or VoiceOver (`AXShowMenu`) without forging
/// synthetic mouse events.
@MainActor
final class CardMenuAnchor {
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "ShelfActions")

    private struct WeakHost {
        weak var view: CardMenuHostView?
    }

    private var registered: [WeakHost] = []

    func register(_ view: CardMenuHostView) {
        registered.removeAll { $0.view == nil || $0.view === view }
        registered.append(WeakHost(view: view))
    }

    func unregister(_ view: CardMenuHostView) {
        registered.removeAll { $0.view == nil || $0.view === view }
    }

    var liveView: CardMenuHostView? {
        registered.last { $0.view?.window != nil }?.view
    }

    var isOnScreen: Bool {
        liveView.flatMap(Self.visibleCenter(in:)) != nil
    }

    /// Center of the card's currently visible bounds, in the view's own coordinate space.
    static func visibleCenter(in view: NSView) -> NSPoint? {
        let seen = view.visibleRect.intersection(view.bounds)
        guard !seen.isEmpty else { return nil }
        return NSPoint(x: seen.midX, y: seen.midY)
    }

    func showActionsWhenReady(context: String = "") async {
        let ready = await PollUntil.holds(timeout: .seconds(1), interval: .milliseconds(50)) { [weak self] in
            self?.isOnScreen == true
        }
        Self.logger.notice("[wait] cardMenuReady=\(ready, privacy: .public) \(context, privacy: .public)")
        showActions(context: context)
    }

    func showActions(context: String = "") {
        guard let view = liveView, view.window != nil else {
            Self.logger.notice("[end] outcome=no-focused-card-menu-view \(context, privacy: .public)")
            return
        }
        view.showContextMenu()
    }
}

/// Transparent AppKit view overlaid on a `ClipboardCard` that responds exclusively to right-clicks, Control-clicks,
/// and programmatic `⌘K` / VoiceOver `AXShowMenu` triggers, letting all left-clicks, drags, hovers, and scrolls pass
/// untouched to SwiftUI.
@MainActor
final class CardMenuHostView: NSView {
    var buildMenu: ((NSView, Bool) -> NSMenu?)?
    var onWillOpen: (() -> Void)?
    var isContextMenuEnabled = true

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // Transparent click-catcher only: disable AppKit's custom-drawing CABackingStore (576 KB/view @2x).
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override var wantsUpdateLayer: Bool {
        true
    }

    override func updateLayer() {}

    override func isAccessibilityElement() -> Bool {
        false
    }

    override func accessibilityChildren() -> [Any]? {
        nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isContextMenuEnabled, let event = NSApp.currentEvent else { return nil }
        // Only intercept the press that begins a context menu — never `.rightMouseUp`, which lingers as
        // `NSApp.currentEvent` after dismissal and would trap hover/cursor/AX hit tests.
        let isContextClick = event.type == .rightMouseDown
            || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
        guard isContextClick else { return nil }
        return super.hitTest(point)
    }

    override func menu(for _: NSEvent) -> NSMenu? {
        guard isContextMenuEnabled else { return nil }
        onWillOpen?()
        return buildMenu?(self, false)
    }

    func showContextMenu() {
        guard isContextMenuEnabled, window != nil,
              let center = CardMenuAnchor.visibleCenter(in: self) else { return }
        onWillOpen?()
        guard let menu = buildMenu?(self, true) else { return }
        menu.popUp(positioning: nil, at: center, in: self)
    }
}

struct CardMenuOverlayView: NSViewRepresentable {
    final class Coordinator {
        weak var selfAnchor: CardMenuAnchor?
        weak var focusAnchor: CardMenuAnchor?
    }

    let isFocused: Bool
    let isEnabled: Bool
    let selfAnchor: CardMenuAnchor
    let focusAnchor: CardMenuAnchor?
    let onWillOpen: @MainActor () -> Void
    let buildMenu: @MainActor (NSView, Bool) -> NSMenu?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> CardMenuHostView {
        let view = CardMenuHostView()
        sync(view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ view: CardMenuHostView, context: Context) {
        sync(view, coordinator: context.coordinator)
    }

    static func dismantleNSView(_ view: CardMenuHostView, coordinator: Coordinator) {
        coordinator.selfAnchor?.unregister(view)
        coordinator.focusAnchor?.unregister(view)
        view.buildMenu = nil
        view.onWillOpen = nil
    }

    private func sync(_ view: CardMenuHostView, coordinator: Coordinator) {
        coordinator.selfAnchor = selfAnchor
        coordinator.focusAnchor = focusAnchor
        view.isContextMenuEnabled = isEnabled
        view.onWillOpen = onWillOpen
        view.buildMenu = buildMenu
        selfAnchor.register(view)
        if isFocused {
            focusAnchor?.register(view)
        } else {
            focusAnchor?.unregister(view)
        }
    }
}
