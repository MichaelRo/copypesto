// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI

/// The window that holds the shelf's hover card. It is a child of the shelf (or the floating window) so it follows it
/// across Spaces and closes with it, and it never becomes key or main, so a click on a card under it still lands
/// and the shelf keeps the keyboard.
@MainActor
final class HoverCardPanel: NSPanel {
    var onPointerInside: ((Bool) -> Void)?
    private let container = HoverCardContainer()
    let hosting = SafeHostingView(pesto: EmptyView())

    init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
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
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        setAccessibilityRole(.window)
        setAccessibilitySubrole(.floatingWindow)
        setAccessibilityLabel(String(localized: "Clip details"))
        hosting.allowsFirstMouse = true
        hosting.autoresizingMask = [.width, .height]
        SafeHostingView.clipRoundedCorners(container, radius: 16)
        container.addSubview(hosting)
        container.onPointerInside = { [weak self] inside in self?.onPointerInside?(inside) }
        contentView = container
    }

    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }
}

/// Reports the pointer entering and leaving the card. SwiftUI's `onHover` is not reliable in a window that is never
/// key, so this uses a tracking area that is active regardless.
@MainActor
private final class HoverCardContainer: NSView {
    var onPointerInside: ((Bool) -> Void)?

    override func layout() {
        super.layout()
        subviews.first?.frame = bounds
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect], owner: self
        ))
    }

    override func mouseEntered(with _: NSEvent) {
        onPointerInside?(true)
    }

    override func mouseExited(with _: NSEvent) {
        onPointerInside?(false)
    }
}

/// One panel for the whole app: only one card is ever open, and a new one replaces the old at once.
@MainActor
final class HoverCardHost {
    static let shared = HoverCardHost()

    /// Above the top edge of the shelf (or the floating window), so the card never covers the chip bar or the clips.
    private static let gap: CGFloat = 8
    private static let edgeInset: CGFloat = 12

    private let panel = HoverCardPanel()
    private var owner: UUID?
    private var anchor: NSView?
    private var contentSize: CGSize = .zero
    private var onReplaced: (() -> Void)?
    private var onEscape: (() -> Void)?
    private var settleTask: Task<Void, Never>?
    private var presenting: PerfInterval?
    private var saveObserver: (any NSObjectProtocol)?
    private(set) var presentationID: UUID?

    private init() {
        panel.onPointerInside = { [weak self] inside in self?.pointerInside?(inside) }
    }

    private var pointerInside: ((Bool) -> Void)?

    struct Target {
        let id: UUID
        let modelID: PersistentIdentifier
        let container: ModelContainer
    }

    struct Request {
        let owner: UUID
        let modelID: PersistentIdentifier
        let container: ModelContainer
        let anchor: NSView
        /// A card with nothing to scroll or press lets every click and the pointer through.
        let takesPointer: Bool
        let content: () -> AnyView
        let onPointerInside: (Bool) -> Void
        let onReplaced: () -> Void
        let onEscape: () -> Void
    }

    func present(_ request: Request) {
        if let current = owner, current != request.owner {
            let replaced = onReplaced
            Task { @MainActor in replaced?() }
        }
        let isNew = owner != request.owner || anchor !== request.anchor
        if isNew {
            presenting?.end()
            presenting = PerfSignposts.shelf.begin("hoverCardPresent")
            observeClip(request.modelID, in: request.container)
        }
        owner = request.owner
        anchor = request.anchor
        onReplaced = request.onReplaced
        onEscape = request.onEscape
        pointerInside = request.onPointerInside
        panel.ignoresMouseEvents = !request.takesPointer
        if isNew { contentSize = .zero }
        let presentation = presentationID
        panel.hosting.setPestoRoot(
            HoverCardEntrance(
                content: request.content(), opensAbove: request.anchor.window.map(Self.opensAbove(over:)) ?? true
            )
            .fixedSize()
            .onGeometryChange(for: CGSize.self, of: \.size) { [weak self] size in
                guard let self, presentationID == presentation else { return }
                sizeChanged(size)
            }
            .id(presentation)
        )
        guard let parent = request.anchor.window else { return }
        if panel.parent != parent {
            panel.parent?.removeChildWindow(panel)
            parent.addChildWindow(panel, ordered: .above)
        }
        if contentSize != .zero { reposition() }
    }

    private func observeClip(_ modelID: PersistentIdentifier, in container: ModelContainer) {
        if let saveObserver { NotificationCenter.default.removeObserver(saveObserver) }
        let presentation = UUID()
        presentationID = presentation
        saveObserver = ModelSaveObserver.observeChanges(in: container) { [weak self] change in
            guard let self, presentationID == presentation,
                  change?.deleted.contains(modelID) == true
                  || change?.updated.contains(modelID) == true else { return }
            let invalidated = onEscape
            dismissAll()
            invalidated?()
        }
    }

    func isPresenting(_ id: UUID) -> Bool {
        owner == id
    }

    /// The first Esc closes the card and only the card; the next one closes the shelf. False when none is open.
    func closeForEscape() -> Bool {
        guard owner != nil, panel.isVisible else {
            dismissAll()
            return false
        }
        let escape = onEscape
        dismissAll()
        escape?()
        return true
    }

    func dismissAll() {
        guard let current = owner else { return }
        dismiss(owner: current)
    }

    func dismiss(owner dismissed: UUID) {
        guard owner == dismissed else { return }
        owner = nil
        presentationID = nil
        if let saveObserver { NotificationCenter.default.removeObserver(saveObserver) }
        saveObserver = nil
        anchor = nil
        onReplaced = nil
        onEscape = nil
        pointerInside = nil
        contentSize = .zero
        settleTask?.cancel()
        panel.hosting.setPestoRoot(EmptyView())
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    /// The first size can be the pre-measurement one (including the 1 px loading placeholder before `clip` arrives),
    /// so ignore placeholder heights and reposition once real content has settled.
    private func sizeChanged(_ size: CGSize) {
        guard size.width > 0, size.height > 2 else { return }
        contentSize = size
        settleTask?.cancel()
        let visible = panel.isVisible
        settleTask = Task { @MainActor [weak self] in
            if visible { await Task.yield() } else { try? await Task.sleep(for: .milliseconds(8)) }
            guard !Task.isCancelled else { return }
            self?.reposition()
        }
    }

    static func opensAbove(over window: NSWindow) -> Bool {
        ShelfPosition.hoverCardOpensAbove(
            hostIsShelf: window is OverlayPanel,
            position: BottomShelfPositioning.position
        )
    }

    /// Centred over the clip it describes and kept inside the shelf and the screen.
    private func reposition() {
        guard contentSize != .zero, let anchor, let window = anchor.window else { return }
        let card = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let screen = window.screen?.visibleFrame ?? .infinite
        let bounds = window.frame.intersection(screen).insetBy(dx: Self.edgeInset, dy: 0)
        let width = contentSize.width
        let height = contentSize.height
        let x = min(max(card.midX - width / 2, bounds.minX), max(bounds.minX, bounds.maxX - width))
        let opensAbove = Self.opensAbove(over: window)
        let y = opensAbove
            ? min(window.frame.maxY + Self.gap, screen.maxY - height)
            : max(window.frame.minY - Self.gap - height, screen.minY)
        panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        panel.invalidateShadow()
        if !panel.isVisible { panel.orderFront(nil) }
        presenting?.end()
        presenting = nil
    }
}

/// The card scales in from 97% and fades over a quick spring; with Reduce Motion it is simply there.
private struct HoverCardEntrance: View {
    let content: AnyView
    /// The card grows out of the edge it touches: the bottom when it sits above the shelf, the top when below it.
    let opensAbove: Bool
    @State private var shown = false

    var body: some View {
        content
            .scaleEffect(shown || Motion.reduceMotion ? 1 : 0.97, anchor: opensAbove ? .bottom : .top)
            .opacity(shown || Motion.reduceMotion ? 1 : 0)
            .onAppear {
                withAnimation(Motion.animation(.pestoQuick)) { shown = true }
            }
    }
}

/// Zero-backing-store anchor `NSView` mounted ONLY while a card's hover detail is presented (0 `NSView`s at rest,
/// 1 while hovering), avoiding 576 KB/card transparent `CABackingStore`s across realized shelf cards.
private final class PassiveHoverAnchorView: NSView {
    var onWindowAttached: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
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

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            onWindowAttached?()
        }
    }
}

private struct HoverCardAnchor: NSViewRepresentable {
    let owner: UUID
    let modelID: PersistentIdentifier
    let container: ModelContainer
    @Binding var isPresented: Bool
    let takesPointer: Bool
    let onPointerInside: (Bool) -> Void
    let onEscape: () -> Void
    let content: () -> AnyView

    final class Coordinator {
        let owner: UUID
        var presentedOwner: UUID?
        var presentedTakesPointer = false

        init(owner: UUID) {
            self.owner = owner
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(owner: owner)
    }

    func makeNSView(context _: Context) -> PassiveHoverAnchorView {
        PassiveHoverAnchorView()
    }

    func updateNSView(_ anchor: PassiveHoverAnchorView, context: Context) {
        let coordinator = context.coordinator
        let presentNow: () -> Void = { [weak anchor] in
            guard let anchor, isPresented, anchor.window != nil else { return }
            anchor.onWindowAttached = nil
            if coordinator.presentedOwner == owner,
               coordinator.presentedTakesPointer == takesPointer,
               HoverCardHost.shared.isPresenting(owner)
            {
                return
            }
            coordinator.presentedOwner = owner
            coordinator.presentedTakesPointer = takesPointer
            HoverCardHost.shared.present(.init(
                owner: owner, modelID: modelID, container: container, anchor: anchor, takesPointer: takesPointer,
                content: content,
                onPointerInside: onPointerInside,
                onReplaced: { [binding = $isPresented] in
                    coordinator.presentedOwner = nil
                    binding.wrappedValue = false
                },
                onEscape: onEscape
            ))
        }
        if isPresented {
            if anchor.window != nil {
                presentNow()
            } else {
                anchor.onWindowAttached = presentNow
            }
        } else {
            anchor.onWindowAttached = nil
            coordinator.presentedOwner = nil
            HoverCardHost.shared.dismiss(owner: owner)
        }
    }

    static func dismantleNSView(_ anchor: PassiveHoverAnchorView, coordinator: Coordinator) {
        anchor.onWindowAttached = nil
        let owner = coordinator.owner
        Task { @MainActor in HoverCardHost.shared.dismiss(owner: owner) }
    }
}

struct HoverCardCallbacks {
    /// The pointer entering and leaving the card.
    let onPointerInside: (Bool) -> Void
    let onEscape: () -> Void
}

extension View {
    /// Shows `content` in the hover-card panel above this view while `isPresented`. `takesPointer` says whether the
    /// card
    /// takes the pointer (it has something to scroll, or a button to press).
    func hoverCard(
        target: HoverCardHost.Target,
        isPresented: Binding<Bool>, takesPointer: Bool, callbacks: HoverCardCallbacks,
        content: @escaping () -> some View
    )
    -> some View {
        background {
            if isPresented.wrappedValue {
                HoverCardAnchor(
                    owner: target.id, modelID: target.modelID, container: target.container,
                    isPresented: isPresented, takesPointer: takesPointer,
                    onPointerInside: callbacks.onPointerInside,
                    onEscape: callbacks.onEscape, content: { AnyView(content()) }
                )
            }
        }
        .onChange(of: isPresented.wrappedValue) { _, shown in
            if !shown { HoverCardHost.shared.dismiss(owner: target.id) }
        }
        .onDisappear {
            HoverCardHost.shared.dismiss(owner: target.id)
        }
    }
}
