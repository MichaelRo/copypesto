// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// The one Clip window (ADR 0016): a titled, key window, since the shelf never becomes key, opened above
/// the shelf without closing it. Asking again brings it forward; it takes the new clip only while nothing is typed in
/// it. Its close button, ⌘W and Esc keep an edit: the text is saved first, and a refused save keeps the window open.
@MainActor
final class TextEditWindowController {
    private let appState: AppState
    private let present: (NSWindow) -> Void
    private let didClose: () -> Void
    private(set) var window: NSWindow?
    private(set) var model: TextEditModel?
    private var closeObserver: (any NSObjectProtocol)?

    static let defaultSize = NSSize(width: 640, height: 620)
    static let minimumSize = NSSize(width: 480, height: 400)
    static let frameName = "PestoClipWindow"

    init(
        appState: AppState,
        present: @escaping (NSWindow) -> Void = { $0.makeKeyAndOrderFront(nil) },
        didClose: @escaping () -> Void = {}
    ) {
        self.appState = appState
        self.present = present
        self.didClose = didClose
    }

    func open(
        clipID: UUID, text: String, revision: String, isMonospaced: Bool, isEditable: Bool = true,
        focusesText: Bool = false, isPinned: Bool = false
    ) {
        if let window, let model {
            let previousID = appState.openTextEditClipID
            model.load(
                clipID: clipID, text: text, revision: revision, isMonospaced: isMonospaced, isEditable: isEditable,
                focusesText: focusesText, isPinned: isPinned
            )
            appState.openTextEditClipID = model.clipID
            if let previousID, previousID != model.clipID, !appState.isOverlayVisible {
                appState.revealedCoverIDs.remove(previousID)
                appState.revealedSecretIDs.remove(previousID)
            }
            present(window)
            return
        }
        let model = TextEditModel(
            clipID: clipID, text: text, revision: revision, isMonospaced: isMonospaced, isEditable: isEditable,
            focusesText: focusesText, isPinned: isPinned,
            makeSnippet: { [appState] id, title, text, revision in
                await appState.makeClipASnippet(id: id, title: title, text: text, revision: revision)
            },
            nameQuestion: { text, selection in
                guard AIAvailability.current.isAvailable else { return nil }
                return await AppState.questionName(in: text, selection: selection)
            },
            save: { [appState] id, draft, revision in
                await appState.saveEditedText(id: id, text: draft, revision: revision)
            }
        )
        model.onClose = { [weak self] in self?.close() }
        model.asksToUnlock = { [appState] in appState.historyLockIsDue }
        let window = makeWindow(model: model)
        self.model = model
        self.window = window
        appState.openTextEditClipID = clipID
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.forget() }
        }
        present(window)
    }

    /// Closes the window and drops the draft (Cancel, Save, the History Lock).
    func close() {
        guard let window else { return }
        if let sheet = window.attachedSheet {
            window.endSheet(sheet, returnCode: .abort)
        }
        window.close()
        forget()
    }

    private func forget() {
        guard window != nil else { return }
        if let closedID = appState.openTextEditClipID {
            appState.openTextEditClipID = nil
            if !appState.isOverlayVisible {
                appState.revealedCoverIDs.remove(closedID)
                appState.revealedSecretIDs.remove(closedID)
            }
        }
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        window = nil
        model = nil
        didClose()
    }

    private func makeWindow(model: TextEditModel) -> NSWindow {
        let window = TextEditWindow(
            contentRect: NSRect(origin: .zero, size: Self.defaultSize),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.onEscape = { [weak model] in model?.escape() }
        window.closeGuard = TextEditCloseGuard(model: model)
        window.delegate = window.closeGuard
        // The title field names the clip; "Clip" stays the window's name for the Window menu and VoiceOver.
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        // The controller owns this window; the default (true) makes AppKit release it on close as well, and the second
        // release crashes in the next display cycle (NSTouchBarFinder, macOS 27).
        window.isReleasedWhenClosed = false
        // Keep Edit Text above the floating Pinned window (.floating) so editing a clip from the floating window
        // never opens behind it.
        window.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        window.title = String(localized: "Clip")
        window.identifier = NSUserInterfaceItemIdentifier(AccessibilityID.textEditWindow)
        window.contentMinSize = Self.minimumSize
        let root = ClipInspectorRoot(model: model).environment(appState)
        let hosting = SafeHostingView(pesto: root)
        hosting.setAccessibilityLabel(String(localized: "Clip"))
        window.contentView = hosting
        window.setContentSize(Self.defaultSize)
        // AppKit keeps a frame name in the real preferences, so only a normal launch remembers the size and place.
        if LaunchMode.current.usesSystemIntegrations {
            let restored = window.setFrameUsingName(Self.frameName)
            window.setFrameAutosaveName(Self.frameName)
            if restored { return window }
        }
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

/// Routes the close button and ⌘W through the model, so an unsaved edit is saved before the window goes.
@MainActor
private final class TextEditCloseGuard: NSObject, NSWindowDelegate {
    weak var model: TextEditModel?

    init(model: TextEditModel) {
        self.model = model
    }

    func windowShouldClose(_: NSWindow) -> Bool {
        model?.windowShouldClose() ?? true
    }

    /// Switching to another app keeps the edit, as leaving the text does (ADR 0016).
    func windowDidResignKey(_: Notification) {
        guard let model else { return }
        Task { await model.saveIfChanged(quietly: true) }
    }
}

private final class TextEditWindow: NSWindow {
    var onEscape: (() -> Void)?
    var closeGuard: TextEditCloseGuard?

    override func cancelOperation(_: Any?) {
        guard (firstResponder as? any NSTextInputClient)?.hasMarkedText() != true else { return }
        onEscape?()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
           event.keyCode == 53,
           event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
           (firstResponder as? any NSTextInputClient)?.hasMarkedText() != true
        {
            onEscape?()
            return
        }
        super.sendEvent(event)
    }
}
