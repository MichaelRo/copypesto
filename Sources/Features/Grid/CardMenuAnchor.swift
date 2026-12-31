// SPDX-License-Identifier: MIT
import AppKit
import os
import PestoCore
import SwiftUI

/// Coordinates native AppKit `NSMenu` presentation across the entire shelf using a **single** shelf-level
/// zero-backing-store `NSView` (`ShelfMenuHostView`) instead of one `NSViewRepresentable` per card. That preserves
/// RenderBox layer-flattening across all cards while guaranteeing frame-1 right-clicks (even under a stationary
/// cursor),
/// `⌘K` keyboard menus, and VoiceOver `AXShowMenu`.
@MainActor
final class CardMenuAnchor {
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "ShelfActions")
    nonisolated static let cardSpacing: CGFloat = 8
    nonisolated static let leadingMargin: CGFloat = 16

    struct Provider {
        let token: UUID
        let isEnabled: @MainActor () -> Bool
        let onWillOpen: @MainActor () -> Void
        let buildMenu: @MainActor (NSView, Bool) -> NSMenu?
    }

    private var providers: [UUID: Provider] = [:]
    private weak var hostView: ShelfMenuHostView?

    func registerHost(_ view: ShelfMenuHostView) {
        hostView = view
    }

    func unregisterHost(_ view: ShelfMenuHostView) {
        if hostView === view { hostView = nil }
    }

    func registerProvider(for id: UUID, provider: Provider) {
        providers[id] = provider
    }

    func unregisterProvider(for id: UUID, token: UUID) {
        if providers[id]?.token == token {
            providers.removeValue(forKey: id)
        }
    }

    func clearProviders() {
        providers.removeAll()
    }

    func provider(for id: UUID) -> Provider? {
        providers[id]
    }

    func isCardOnScreen(at index: Int) -> Bool {
        guard let hostView, hostView.window != nil else { return false }
        return hostView.visibleCardCenter(at: index) != nil
    }

    func showActionsWhenReady(for id: UUID, atIndex index: Int, context: String = "") async {
        if !isCardOnScreen(at: index) {
            let ready = await PollUntil.holds(timeout: .seconds(1), interval: .milliseconds(30)) { [weak self] in
                self?.isCardOnScreen(at: index) == true
            }
            Self.logger.notice("[wait] cardMenuReady=\(ready, privacy: .public) \(context, privacy: .public)")
        }
        showMenu(for: id, atIndex: index, context: context)
    }

    func showMenu(for id: UUID, atIndex index: Int? = nil, context: String = "") {
        guard let hostView, hostView.window != nil, let provider = providers[id], provider.isEnabled() else {
            Self.logger.notice("[end] outcome=no-card-menu-provider \(context, privacy: .public)")
            return
        }
        let point = index.flatMap { hostView.visibleCardCenter(at: $0) }
            ?? hostView.centerForItem(id)
            ?? NSPoint(x: hostView.bounds.midX, y: hostView.bounds.midY)
        provider.onWillOpen()
        guard let menu = provider.buildMenu(hostView, true) else { return }
        if let window = hostView.window,
           let event = NSEvent.mouseEvent(
               with: .rightMouseDown,
               location: hostView.convert(point, to: nil),
               modifierFlags: [],
               timestamp: ProcessInfo.processInfo.systemUptime,
               windowNumber: window.windowNumber,
               context: nil,
               eventNumber: 0,
               clickCount: 1,
               pressure: 0
           )
        {
            // `NSMenu.popUpContextMenu` flips the menu upward from a bottom-edge shelf just like right-click;
            // `menu.popUp(positioning:at:in:)` clips to ~4 items on macOS 15–27.
            NSMenu.popUpContextMenu(menu, with: event, for: hostView)
        } else {
            menu.popUp(positioning: nil, at: point, in: hostView)
        }
    }

    struct Geometry {
        let bounds: NSRect
        let scrollOffsetX: CGFloat
        let cardSize: CGSize
        var spacing: CGFloat = CardMenuAnchor.cardSpacing
        var leadingMargin: CGFloat = CardMenuAnchor.leadingMargin
        let isRTL: Bool
    }

    /// O(1) hit-test from a point in `ShelfMenuHostView`'s flipped bounds to the displayed card index.
    /// Returns `nil` for clicks in the 8 pt gap, leading/trailing margins, vertical lift room, or past the last card.
    static func cardIndex(at point: NSPoint, in geometry: Geometry, itemCount: Int) -> Int? {
        guard itemCount > 0, geometry.cardSize.width > 0, geometry.cardSize.height > 0,
              geometry.bounds.contains(point) else { return nil }
        let verticalPad = max(0, (geometry.bounds.height - geometry.cardSize.height) / 2)
        guard point.y >= verticalPad, point.y <= verticalPad + geometry.cardSize.height else { return nil }
        let fromLeading = geometry.isRTL ? (geometry.bounds.width - point.x) : point.x
        let contentX = fromLeading + geometry.scrollOffsetX - geometry.leadingMargin
        guard contentX >= 0 else { return nil }
        let stride = geometry.cardSize.width + geometry.spacing
        let index = Int(floor(contentX / stride))
        guard index >= 0, index < itemCount else { return nil }
        let withinCard = contentX - CGFloat(index) * stride
        guard withinCard <= geometry.cardSize.width else { return nil }
        return index
    }

    /// Visible center point of card `index` in `ShelfMenuHostView`'s flipped bounds, or `nil` when scrolled offscreen.
    static func cardCenter(at index: Int, in geometry: Geometry) -> NSPoint? {
        guard index >= 0, geometry.bounds.width > 0, geometry.bounds.height > 0 else { return nil }
        let stride = geometry.cardSize.width + geometry.spacing
        let leading = geometry.leadingMargin + CGFloat(index) * stride - geometry.scrollOffsetX
        let minX = geometry.isRTL ? (geometry.bounds.width - leading - geometry.cardSize.width) : leading
        let cardRect = NSRect(
            x: minX,
            y: max(0, (geometry.bounds.height - geometry.cardSize.height) / 2),
            width: geometry.cardSize.width,
            height: geometry.cardSize.height
        )
        let visible = cardRect.intersection(geometry.bounds)
        guard !visible.isEmpty, visible.width >= 1 else { return nil }
        return NSPoint(x: visible.midX, y: visible.midY)
    }
}

/// Single transparent zero-backing-store AppKit overlay on `GridView` that intercepts right-clicks and Control-clicks
/// on cards in O(1), letting all left-clicks, drags, hovers, scrolls, inline rename menus, and background clicks pass
/// untouched to SwiftUI.
@MainActor
final class ShelfMenuHostView: NSView {
    weak var anchor: CardMenuAnchor?
    weak var scrollTrigger: ShelfScrollTrigger?
    var cardSize: CGSize = .zero
    var isRTL = false
    var itemCount: (() -> Int)?
    var itemIDAt: ((Int) -> UUID?)?
    var indexOfItem: ((UUID) -> Int?)?
    var buildBackgroundMenu: (() -> NSMenu?)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override var isFlipped: Bool {
        true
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

    private var currentGeometry: CardMenuAnchor.Geometry {
        CardMenuAnchor.Geometry(
            bounds: bounds,
            scrollOffsetX: scrollTrigger?.scrollOffsetX ?? 0,
            cardSize: cardSize,
            isRTL: isRTL
        )
    }

    private func hitCardProvider(at localPoint: NSPoint) -> CardMenuAnchor.Provider? {
        let count = itemCount?() ?? 0
        guard let index = CardMenuAnchor.cardIndex(at: localPoint, in: currentGeometry, itemCount: count),
              let id = itemIDAt?(index),
              let provider = anchor?.provider(for: id),
              provider.isEnabled() else { return nil }
        return provider
    }

    func visibleCardCenter(at index: Int) -> NSPoint? {
        CardMenuAnchor.cardCenter(at: index, in: currentGeometry)
    }

    func centerForItem(_ id: UUID) -> NSPoint? {
        indexOfItem?(id).flatMap(visibleCardCenter(at:))
    }

    /// O(1) hit-test from a window point to the displayed card's UUID for shelf-level native drag (P1-1).
    func hitCardID(atWindowPoint locationInWindow: NSPoint) -> UUID? {
        let local = convert(locationInWindow, from: nil)
        let count = itemCount?() ?? 0
        guard let index = CardMenuAnchor.cardIndex(at: local, in: currentGeometry, itemCount: count) else {
            return nil
        }
        return itemIDAt?(index)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let event = NSApp.currentEvent else { return nil }
        // Only intercept the press that begins a context menu — never `.rightMouseUp`, which lingers as
        // `NSApp.currentEvent` after dismissal and would trap hover/cursor/AX hit tests.
        let isContextClick = event.type == .rightMouseDown
            || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
        guard isContextClick else { return nil }
        let local = convert(point, from: superview)
        // Over a card, only its own menu is offered (and none while its provider is off, as when its title is being
        // renamed, so the field keeps its Cut/Copy/Paste menu); the background menu is for the space between and
        // after the cards.
        let count = itemCount?() ?? 0
        let overCard = CardMenuAnchor.cardIndex(at: local, in: currentGeometry, itemCount: count) != nil
        if overCard { return hitCardProvider(at: local) != nil ? super.hitTest(point) : nil }
        return buildBackgroundMenu != nil ? super.hitTest(point) : nil
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let local = convert(event.locationInWindow, from: nil)
        if let provider = hitCardProvider(at: local) {
            provider.onWillOpen()
            return provider.buildMenu(self, false)
        }
        return buildBackgroundMenu?()
    }
}

struct ShelfMenuOverlayView: NSViewRepresentable {
    final class Coordinator {
        weak var anchor: CardMenuAnchor?
        weak var dragCoordinator: CardDragCoordinator?
    }

    let anchor: CardMenuAnchor
    var dragCoordinator: CardDragCoordinator?
    let scrollTrigger: ShelfScrollTrigger
    let cardSize: CGSize
    let isRTL: Bool
    let itemCount: @MainActor () -> Int
    let itemIDAt: @MainActor (Int) -> UUID?
    let indexOfItem: @MainActor (UUID) -> Int?
    var buildBackgroundMenu: (@MainActor () -> NSMenu?)?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> ShelfMenuHostView {
        let view = ShelfMenuHostView()
        sync(view, coordinator: context.coordinator)
        return view
    }

    func updateNSView(_ view: ShelfMenuHostView, context: Context) {
        sync(view, coordinator: context.coordinator)
    }

    static func dismantleNSView(_ view: ShelfMenuHostView, coordinator: Coordinator) {
        coordinator.anchor?.unregisterHost(view)
        coordinator.dragCoordinator?.detachHostView(view)
        view.itemCount = nil
        view.itemIDAt = nil
        view.indexOfItem = nil
        view.buildBackgroundMenu = nil
    }

    private func sync(_ view: ShelfMenuHostView, coordinator: Coordinator) {
        coordinator.anchor = anchor
        coordinator.dragCoordinator = dragCoordinator
        view.anchor = anchor
        view.scrollTrigger = scrollTrigger
        view.cardSize = cardSize
        view.isRTL = isRTL
        view.itemCount = itemCount
        view.itemIDAt = itemIDAt
        view.indexOfItem = indexOfItem
        view.buildBackgroundMenu = buildBackgroundMenu
        anchor.registerHost(view)
        dragCoordinator?.attachHostView(view)
    }
}
