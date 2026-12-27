// SPDX-License-Identifier: MIT
import AppKit
import SwiftUI

/// Drags Pesto itself, as Finder would: a file URL on the pasteboard. AppKit rather than SwiftUI's `onDrag`, which
/// needs a key window, and this panel is never key.
struct AppDragSource: NSViewRepresentable {
    let bundle: URL
    let onHover: (Bool) -> Void
    let onDrag: (Bool) -> Void

    func makeNSView(context: Context) -> AppDragView {
        let view = AppDragView(bundle: bundle)
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: AppDragView, context _: Context) {
        view.onHover = onHover
        view.onDrag = onDrag
    }
}

final class AppDragView: NSView, NSDraggingSource {
    /// Never a move, which would take Pesto out of Applications.
    nonisolated static let operations: NSDragOperation = [.copy, .link, .generic]

    var onHover: ((Bool) -> Void)?
    var onDrag: ((Bool) -> Void)?
    private let bundle: URL

    init(bundle: URL) {
        self.bundle = bundle
        super.init(frame: .zero)
        setAccessibilityElement(false)
        // `activeAlways`: the panel is not key, and a cursor rect works only in a key window.
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self
        ))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    override var mouseDownCanMoveWindow: Bool {
        false
    }

    override func cursorUpdate(with _: NSEvent) {
        NSCursor.openHand.set()
    }

    override func mouseEntered(with _: NSEvent) {
        onHover?(true)
    }

    override func mouseExited(with _: NSEvent) {
        onHover?(false)
    }

    override func mouseDown(with _: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        beginDraggingSession(
            with: [makeItem(at: convert(event.locationInWindow, from: nil))],
            event: event,
            source: self
        )
    }

    func makeItem(at point: CGPoint) -> NSDraggingItem {
        let item = NSDraggingItem(pasteboardWriter: bundle as NSURL)
        let icon = NSWorkspace.shared.icon(forFile: bundle.path)
        item.setDraggingFrame(CGRect(x: point.x - 32, y: point.y - 32, width: 64, height: 64), contents: icon)
        return item
    }

    nonisolated func draggingSession(_: NSDraggingSession, sourceOperationMaskFor _: NSDraggingContext)
        -> NSDragOperation
    {
        Self.operations
    }

    func draggingSession(_: NSDraggingSession, willBeginAt _: NSPoint) {
        onDrag?(true)
    }

    func draggingSession(_: NSDraggingSession, endedAt _: NSPoint, operation _: NSDragOperation) {
        onDrag?(false)
    }

    nonisolated func ignoreModifierKeys(for _: NSDraggingSession) -> Bool {
        true
    }
}
