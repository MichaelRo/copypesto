// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// A borderless, non-activating panel that can take typing without bringing Pesto forward, so the app being pasted into
/// stays frontmost (ADR 0009, ADR 0016).
final class FillInPromptPanel: NSPanel {
    var onEscape: (() -> Void)?

    init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        isReleasedWhenClosed = false
        isFloatingPanel = true
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        setAccessibilityRole(.window)
        setAccessibilitySubrole(.floatingWindow)
        setAccessibilityLabel(String(localized: "Fill in snippet"))
    }

    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        false
    }

    override func cancelOperation(_: Any?) {
        onEscape?()
    }
}

/// Asks for the values a snippet needs, as part of the paste task: cancelling the task (sleep, lock, a newer paste)
/// closes the panel and answers nil, exactly as Escape does.
@MainActor
final class FillInPromptWindowController {
    private var panel: FillInPromptPanel?
    private var continuation: CheckedContinuation<SnippetFills?, Never>?

    var isShowing: Bool {
        continuation != nil
    }

    func ask(title: String, fields: [SnippetField], initial: SnippetFills) async -> SnippetFills? {
        guard !fields.isEmpty else { return initial }
        finish(nil)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<SnippetFills?, Never>) in
                self.continuation = continuation
                let model = FillInPromptModel(title: title, fields: fields, fills: initial)
                model.onSubmit = { [weak self, weak model] in self?.finish(model?.fills) }
                model.onCancel = { [weak self] in self?.finish(nil) }
                show(model)
                if Task.isCancelled { finish(nil) }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(nil) }
        }
    }

    func cancel() {
        finish(nil)
    }

    private func show(_ model: FillInPromptModel) {
        let panel = FillInPromptPanel()
        panel.onEscape = { [weak self] in self?.finish(nil) }
        let view = FillInPromptView(model: model)
        let hosting = SafeHostingView(pesto: view)
        let measured = SafeHostingView.measuredSize(
            pesto: view, in: CGSize(width: 340, height: 640)
        )
        let size = CGSize(width: max(measured.width, 340), height: max(measured.height, 120))
        hosting.frame = NSRect(origin: .zero, size: size)
        SafeHostingView.clipRoundedCorners(hosting, radius: 14)
        panel.contentView = hosting
        panel.setContentSize(size)
        if let screen = TargetScreen.current() ?? NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(
                x: frame.midX - size.width / 2,
                y: frame.midY - size.height / 2 + frame.height / 8
            ))
        }
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
    }

    private func finish(_ fills: SnippetFills?) {
        panel?.orderOut(nil)
        panel = nil
        let pending = continuation
        continuation = nil
        pending?.resume(returning: fills)
    }
}
