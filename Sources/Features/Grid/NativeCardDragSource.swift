// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Environment key providing the active `CardDragCoordinator` to `ClipboardCard` views inside `GridView`.
extension EnvironmentValues {
    @Entry var cardDragCoordinator: CardDragCoordinator?
}

/// Manages a single window-scoped AppKit `NSDraggingSource` lifecycle for all mounted `ClipboardCard`s in a host
/// (`Shelf` or `Floating Window`). Keeps all card clicks, buttons, hover, context menus, and scroll-wheel events
/// untouched by using zero-hit-test background anchors and initiating `beginDraggingSession` only after a 4 pt drag.
@MainActor
final class CardDragCoordinator {
    struct AnchorEntry {
        weak var view: NSView?
        let isAllowed: () -> Bool
        let makeSession: (NSPoint, CGFloat) -> CardDragSession?
    }

    /// Lightweight shelf-level provider registered without allocating a per-card `NSView` (P1-1).
    struct ProviderEntry {
        let token: UUID
        let isAllowed: () -> Bool
        let makeSession: (NSPoint, CGFloat) -> CardDragSession?
    }

    private struct PendingDrag {
        let itemID: UUID
        weak var view: NSView?
        let originInWindow: NSPoint
        let downEvent: NSEvent
    }

    private static let dragThreshold: CGFloat = 4

    weak var appState: AppState?
    var host: GridHost
    var isBlocked: () -> Bool = { false }
    private var anchors: [UUID: AnchorEntry] = [:]
    private var providers: [UUID: ProviderEntry] = [:]
    private weak var shelfHostView: ShelfMenuHostView?
    // AppKit event-monitor token is only mutated on @MainActor and removed once in deinit after all references are
    // gone.
    private nonisolated(unsafe) var localMonitor: Any?
    private weak var monitoredWindow: NSWindow?
    private var pending: PendingDrag?
    private var activeSession: CardDragSession?

    init(host: GridHost = .shelf) {
        self.host = host
    }

    deinit {
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    func attachHostView(_ view: ShelfMenuHostView) {
        shelfHostView = view
        if monitoredWindow == nil, let window = view.window {
            monitoredWindow = window
        }
    }

    func detachHostView(_ view: ShelfMenuHostView) {
        if shelfHostView === view { shelfHostView = nil }
    }

    func registerProvider(
        id: UUID,
        token: UUID,
        isAllowed: @escaping () -> Bool,
        makeSession: @escaping (NSPoint, CGFloat) -> CardDragSession?
    ) {
        providers[id] = ProviderEntry(token: token, isAllowed: isAllowed, makeSession: makeSession)
    }

    func unregisterProvider(id: UUID, token: UUID) {
        if providers[id]?.token == token {
            providers.removeValue(forKey: id)
        }
    }

    func clearProviders() {
        providers.removeAll()
        pending = nil
    }

    var registeredProviderCount: Int {
        providers.count
    }

    func register(
        id: UUID,
        view: NSView,
        isAllowed: @escaping () -> Bool,
        makeSession: @escaping (NSPoint, CGFloat) -> CardDragSession?
    ) {
        anchors[id] = AnchorEntry(view: view, isAllowed: isAllowed, makeSession: makeSession)
        if monitoredWindow == nil, let window = view.window {
            monitoredWindow = window
        }
    }

    func unregister(id: UUID, view: NSView) {
        if anchors[id]?.view === view || anchors[id]?.view == nil {
            anchors.removeValue(forKey: id)
        }
    }

    func setActive(_ active: Bool, host: GridHost, appState: AppState, isBlocked: @escaping () -> Bool = { false }) {
        self.host = host
        self.appState = appState
        self.isBlocked = isBlocked
        if active {
            installMonitorIfNeeded()
        } else {
            removeMonitor()
            pending = nil
            // Keep live mounted anchors across transient hide -> reopen so `.equatable()` cards remain draggable under
            // VoiceOver without requiring every card body to re-run; only prune deallocated views.
            anchors = anchors.filter { $0.value.view != nil }
        }
    }

    func attachWindow(_ window: NSWindow?) {
        if let window {
            monitoredWindow = window
        }
    }

    var registeredAnchorCount: Int {
        anchors.count
    }

    private func installMonitorIfNeeded() {
        guard localMonitor == nil else { return }
        localMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            guard let self else { return event }
            return self.handleEvent(event)
        }
    }

    private func removeMonitor() {
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
    }

    private func handleEvent(_ event: NSEvent) -> NSEvent? {
        guard activeSession == nil,
              let monitoredWindow,
              let window = event.window,
              window === monitoredWindow else
        {
            if event.type == .leftMouseUp { pending = nil }
            return event
        }
        switch event.type {
        case .leftMouseDown:
            pending = nil
            guard event.clickCount == 1,
                  !isBlocked(),
                  !Self.hitsInteractiveControl(in: window, at: event.locationInWindow),
                  let hit = hitAnchor(in: window, at: event.locationInWindow) else { return event }
            pending = PendingDrag(
                itemID: hit.id, view: hit.view, originInWindow: event.locationInWindow, downEvent: event
            )
            return event

        case .leftMouseDragged:
            guard let pending, let view = pending.view, view.window === window, !isBlocked() else {
                self.pending = nil
                return event
            }
            let distance = hypot(
                event.locationInWindow.x - pending.originInWindow.x,
                event.locationInWindow.y - pending.originInWindow.y
            )
            guard distance >= Self.dragThreshold else { return event }
            self.pending = nil
            let localOrigin = view.convert(pending.originInWindow, from: nil)
            let scale = window.backingScaleFactor
            let session: CardDragSession? = if let provider = providers[pending.itemID], provider.isAllowed() {
                provider.makeSession(localOrigin, scale)
            } else if let entry = anchors[pending.itemID], entry.isAllowed() {
                entry.makeSession(localOrigin, scale)
            } else {
                nil
            }
            guard let session, !session.items.isEmpty else { return event }
            activeSession = session
            session.onFinish = { [weak self] in self?.activeSession = nil }
            view.beginDraggingSession(with: session.items, event: pending.downEvent, source: session)
            return nil

        case .leftMouseUp:
            pending = nil
            return event

        default:
            return event
        }
    }

    /// Rejects drags starting on interactive AppKit controls (buttons, text fields, text editors, scrollbars) while
    /// still letting users drag cards freely when the Search field in the command bar has keyboard focus.
    private static func hitsInteractiveControl(in window: NSWindow, at locationInWindow: NSPoint) -> Bool {
        var current = window.contentView?.hitTest(locationInWindow)
        while let view = current {
            if view is NSControl || view is NSTextView || view is NSScroller {
                return true
            }
            current = view.superview
        }
        return false
    }

    private func hitAnchor(in window: NSWindow, at locationInWindow: NSPoint) -> (id: UUID, view: NSView)? {
        if let shelfHostView, shelfHostView.window === window, !shelfHostView.isHiddenOrHasHiddenAncestor,
           let id = shelfHostView.hitCardID(atWindowPoint: locationInWindow),
           let provider = providers[id], provider.isAllowed()
        {
            return (id, shelfHostView)
        }
        for (id, entry) in anchors {
            guard let view = entry.view, view.window === window, !view.isHiddenOrHasHiddenAncestor else { continue }
            let point = view.convert(locationInWindow, from: nil)
            if view.visibleRect.contains(point), entry.isAllowed() {
                return (id, view)
            }
        }
        return nil
    }
}

/// Zero-hit-test background `NSView` registering a card's geometry and drag-session factory with `CardDragCoordinator`.
struct CardDragAnchor: NSViewRepresentable {
    let itemID: UUID
    let coordinator: CardDragCoordinator?
    let isAllowed: () -> Bool
    let makeSession: (NSPoint, CGFloat) -> CardDragSession?

    final class PassiveAnchorView: NSView {
        weak var coordinator: CardDragCoordinator?
        var itemID: UUID?

        override func hitTest(_: NSPoint) -> NSView? {
            nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil, let itemID {
                coordinator?.unregister(id: itemID, view: self)
            }
        }
    }

    func makeNSView(context _: Context) -> PassiveAnchorView {
        let view = PassiveAnchorView()
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: PassiveAnchorView, context _: Context) {
        if let previousID = view.itemID, previousID != itemID {
            view.coordinator?.unregister(id: previousID, view: view)
        }
        view.coordinator = coordinator
        view.itemID = itemID
        coordinator?.register(id: itemID, view: view, isAllowed: isAllowed, makeSession: makeSession)
    }

    static func dismantleNSView(_ view: PassiveAnchorView, coordinator _: ()) {
        if let itemID = view.itemID {
            view.coordinator?.unregister(id: itemID, view: view)
        }
        view.coordinator = nil
        view.itemID = nil
    }
}

/// Native AppKit `NSDraggingSource` session replacing SwiftUI `.onDrag` and all mouse-button polling watchdogs.
/// Delivers exact `willBeginAt`, `movedTo` (for `ShelfDragClearance` + Trackpad Drag Lock), and `endedAt`.
@MainActor
final class CardDragSession: NSObject, NSDraggingSource {
    let items: [NSDraggingItem]
    let draggedIDs: [UUID]
    let host: GridHost
    let allowsExternal: Bool
    weak var appState: AppState?
    var onFinish: (() -> Void)?
    /// Keeps promise/pasteboard delegates alive for the full lifetime of the drag session.
    private let retainedProviders: [AnyObject]

    init(
        items: [NSDraggingItem],
        draggedIDs: [UUID],
        host: GridHost,
        allowsExternal: Bool,
        appState: AppState?,
        retainedProviders: [AnyObject]
    ) {
        self.items = items
        self.draggedIDs = draggedIDs
        self.host = host
        self.allowsExternal = allowsExternal
        self.appState = appState
        self.retainedProviders = retainedProviders
    }

    nonisolated func draggingSession(
        _: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
    )
    -> NSDragOperation {
        if context == .withinApplication { return [.copy, .move] }
        return allowsExternal ? .copy : []
    }

    func draggingSession(_: NSDraggingSession, willBeginAt _: NSPoint) {
        guard let appState else { return }
        appState.draggingHost = host
        appState.draggingPinboardID = nil
        appState.isDragging = true
        appState.draggingItemIDs = draggedIDs
    }

    func draggingSession(_: NSDraggingSession, movedTo _: NSPoint) {
        guard host == .shelf else { return }
        // `movedTo` passes the dragging image's lower-left origin, not the cursor; `NSEvent.mouseLocation` is the true
        // pointer screen coordinate that `ShelfDragClearance` expects.
        appState?.onShelfDragMoved?(NSEvent.mouseLocation)
    }

    func draggingSession(_: NSDraggingSession, endedAt _: NSPoint, operation _: NSDragOperation) {
        defer { onFinish?() }
        guard let appState else { return }
        appState.draggingItemIDs = []
        appState.draggingHost = nil
        if appState.draggingPinboardID == nil {
            appState.isDragging = false
        }
        switch host {
        case .shelf:
            appState.onShelfDragEnded?()
        case .pinnedWindow:
            appState.onPinnedDragEnded?()
        }
    }
}

/// Keeps `CardDragCoordinator`'s local event monitor active strictly while its host window is visible and unlocked.
struct GridDragLifecycleModifier: ViewModifier {
    let coordinator: CardDragCoordinator
    let host: GridHost
    let isVisible: Bool
    let isBlocked: () -> Bool
    let appState: AppState

    private var isActive: Bool {
        isVisible && !appState.isHistoryLocked
    }

    func body(content: Content) -> some View {
        content
            .background(HostWindowReader { coordinator.attachWindow($0) })
            .onAppear { coordinator.setActive(isActive, host: host, appState: appState, isBlocked: isBlocked) }
            .onDisappear { coordinator.setActive(false, host: host, appState: appState, isBlocked: isBlocked) }
            .onChange(of: isActive) { _, active in
                coordinator.setActive(active, host: host, appState: appState, isBlocked: isBlocked)
            }
    }
}
