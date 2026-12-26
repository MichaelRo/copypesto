// SPDX-License-Identifier: MIT
import AppKit
import SwiftUI

/// Drags Pesto itself, as Finder would: a file URL on the pasteboard. AppKit rather than SwiftUI's `onDrag`, which
/// needs a key window, and this panel is never key.
struct AppDragSource: NSViewRepresentable {
    let bundle: URL

    func makeNSView(context _: Context) -> AppDragView {
        AppDragView(bundle: bundle)
    }

    func updateNSView(_: AppDragView, context _: Context) {}
}

final class AppDragView: NSView, NSDraggingSource {
    /// Never a move, which would take Pesto out of Applications.
    nonisolated static let operations: NSDragOperation = [.copy, .link, .generic]

    private let bundle: URL

    init(bundle: URL) {
        self.bundle = bundle
        super.init(frame: .zero)
        setAccessibilityElement(false)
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

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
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

    nonisolated func ignoreModifierKeys(for _: NSDraggingSession) -> Bool {
        true
    }
}
