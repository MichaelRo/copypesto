// SPDX-License-Identifier: MIT
import AppKit
import Foundation
import PestoCore
import SwiftData
import SwiftUI
import Testing
@testable import Pesto

extension HostedGlobals {
    @Suite("The one Edit Text window and its draft", .serialized)
    @MainActor
    struct TextEditWindowControllerTests {
        private let state = AppState()

        private func controller(closed: @escaping () -> Void = {}) -> TextEditWindowController {
            TextEditWindowController(appState: state, present: { _ in }, didClose: closed)
        }

        @Test("opening makes one titled, resizable window that the controller keeps and AppKit does not release")
        func whenOpened_thenOneRetainedWindow() throws {
            let editor = controller()
            let id = UUID()

            editor.open(clipID: id, text: "hello", revision: "r", isMonospaced: true)

            let window = try #require(editor.window)
            #expect(window.title == "Clip")
            #expect(window.level.rawValue > NSWindow.Level.floating.rawValue)
            #expect(window.identifier?.rawValue == AccessibilityID.textEditWindow)
            #expect(window.styleMask.contains(.resizable))
            #expect(window.styleMask.contains(.titled))
            #expect(!window.isReleasedWhenClosed)
            #expect(window.contentView is SafeHostingView)
            #expect(editor.model?.clipID == id)
            #expect(editor.model?.draft == "hello")
            #expect(editor.model?.isMonospaced == true)
            editor.close()
        }

        @Test("asking for another clip with nothing typed gives the same window the new clip")
        func whenOpenedAgainUntouched_thenTheSameWindowTakesTheNewClip() throws {
            let editor = controller()
            editor.open(clipID: UUID(), text: "first", revision: "r", isMonospaced: false)
            let window = try #require(editor.window)
            let second = UUID()

            editor.open(clipID: second, text: "second", revision: "r", isMonospaced: false)

            #expect(editor.window === window)
            #expect(editor.model?.clipID == second)
            #expect(editor.model?.draft == "second")
            editor.close()
        }

        @Test("asking for another clip while a draft is unsaved keeps the draft and its clip")
        func whenOpenedAgainWithADraft_thenTheDraftStays() {
            let editor = controller()
            let first = UUID()
            editor.open(clipID: first, text: "first", revision: "r", isMonospaced: false)
            editor.model?.draft = "first, changed"

            editor.open(clipID: UUID(), text: "second", revision: "r", isMonospaced: false)

            #expect(editor.model?.clipID == first)
            #expect(editor.model?.draft == "first, changed")
            editor.close()
        }

        @Test(
            "Esc closes the window, keeps the edit (here refused: no store) and lets the Dock icon go on a second Esc"
        )
        func whenEscapedTwiceAfterARefusal_thenClosedAndForgotten() async {
            var closes = 0
            let editor = controller { closes += 1 }
            editor.open(clipID: UUID(), text: "text", revision: "r", isMonospaced: false)
            editor.model?.draft = "unsaved"

            await editor.model?.escape()?.value
            #expect(editor.window != nil, "a save this state cannot make keeps the window with its words")
            await editor.model?.escape()?.value

            #expect(editor.window == nil)
            #expect(editor.model == nil)
            #expect(closes == 1)
        }

        @Test("the window's own close button with nothing typed closes and forgets it")
        func whenClosedByTheWindow_thenForgotten() throws {
            var closes = 0
            let editor = controller { closes += 1 }
            editor.open(clipID: UUID(), text: "text", revision: "r", isMonospaced: false)

            try #require(editor.window).performClose(nil)

            #expect(editor.window == nil)
            #expect(closes == 1)
        }

        @Test("the close button with an unsaved edit saves first, so a refused save keeps the window with the words")
        func whenClosedByTheWindowWithAnEdit_thenItTriesToSaveFirst() async throws {
            let editor = controller()
            editor.open(clipID: UUID(), text: "text", revision: "r", isMonospaced: false)
            let model = try #require(editor.model)
            model.draft = "new text"

            try #require(editor.window).performClose(nil)
            for _ in 0..<50 where model.message == nil {
                try await Task.sleep(for: .milliseconds(10))
            }

            #expect(editor.window != nil)
            #expect(model.message == TextEditPolicy.failedMessage)
            editor.close()
        }

        @Test("Show Details opens with nothing focused; Edit Text focuses the text")
        func whenOpened_thenOnlyEditTextAsksForFocus() {
            let editor = controller()
            editor.open(clipID: UUID(), text: "a", revision: "r", isMonospaced: false)
            #expect(editor.model?.focusesText == false)
            editor.close()
            editor.open(clipID: UUID(), text: "a", revision: "r", isMonospaced: false, focusesText: true)
            #expect(editor.model?.focusesText == true)
            editor.close()
        }

        @Test("unmodified Esc while the text view is first responder closes the editor")
        func whenEscapePressedInTextView_thenCanceledAndClosed() throws {
            var closes = 0
            let editor = controller { closes += 1 }
            editor.open(clipID: UUID(), text: "hello", revision: "r", isMonospaced: false)
            let window = try #require(editor.window)
            window.orderBack(nil)
            window.displayIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            let textView = try #require(firstTextView(in: window.contentView))
            window.makeFirstResponder(textView)
            #expect(window.firstResponder === textView)

            let escape = try #require(NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}",
                isARepeat: false,
                keyCode: 53
            ))
            window.sendEvent(escape)

            #expect(editor.window == nil)
            #expect(editor.model == nil)
            #expect(closes == 1)
        }

        @Test("Esc during IME marked text composition keeps the editor open")
        func whenEscapePressedWithMarkedText_thenEditorStaysOpen() throws {
            var closes = 0
            let editor = controller { closes += 1 }
            editor.open(clipID: UUID(), text: "hello", revision: "r", isMonospaced: false)
            let window = try #require(editor.window)
            window.orderBack(nil)
            window.displayIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            let textView = try #require(firstTextView(in: window.contentView))
            window.makeFirstResponder(textView)
            textView.setMarkedText(
                "あ",
                selectedRange: NSRange(location: 1, length: 0),
                replacementRange: NSRange(location: NSNotFound, length: 0)
            )
            #expect(textView.hasMarkedText())

            let escape = try #require(NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}",
                isARepeat: false,
                keyCode: 53
            ))
            window.sendEvent(escape)

            #expect(editor.window != nil)
            #expect(editor.model != nil)
            #expect(closes == 0)
            editor.close()
        }

        private func firstTextView(in view: NSView?) -> NSTextView? {
            guard let view else { return nil }
            if let textView = view as? NSTextView { return textView }
            for subview in view.subviews {
                if let match = firstTextView(in: subview) { return match }
            }
            return nil
        }

        @Test("History Lock closes the open editor and drops its unsaved draft")
        func whenHistoryLocks_thenEditorClosesAndDropsDraft() {
            let lockState = AppState()
            var closes = 0
            let editor = TextEditWindowController(appState: lockState, present: { _ in }, didClose: { closes += 1 })
            lockState.closeTextEditor = { editor.close() }

            let savedEnabled = AppDefaults.store.value(for: Setting.biometricLockEnabled)
            let savedSwitched = AppDefaults.store.value(for: Setting.historyLockSwitchedOnAt)
            defer {
                AppDefaults.store.set(savedEnabled, for: Setting.biometricLockEnabled)
                AppDefaults.store.set(savedSwitched, for: Setting.historyLockSwitchedOnAt)
            }
            AppDefaults.store.set(true, for: Setting.biometricLockEnabled)

            editor.open(clipID: UUID(), text: "original", revision: "r", isMonospaced: false)
            editor.model?.draft = "unsaved draft"

            lockState.lockHistory()
            #expect(editor.window == nil)
            #expect(editor.model == nil)
            #expect(closes == 1)

            editor.open(clipID: UUID(), text: "second", revision: "r", isMonospaced: false)
            editor.model?.draft = "second draft"
            lockState.completeUnlock(at: Date(timeIntervalSince1970: 0))
            HistoryLockPolicy.lockWasSwitchedOn(at: Date().addingTimeInterval(1))
            lockState.checkAndApplyBiometricLock(closesTextEditor: true)

            #expect(editor.window == nil)
            #expect(editor.model == nil)
            #expect(closes == 2)
        }

        @Test(
            "VoiceOver exposes Edit Text on an editable card, omits it when covered or masked, and invokes the action"
        )
        func whenCardHosted_thenEditTextAccessibilityActionMatchesConcealment() throws {
            let container = try ModelContainerSetup.makeInMemory()
            let context = ModelContext(container)
            let blob = ClipboardBlob(
                encryptedData: Data("hello".utf8), nonceData: Data(repeating: 1, count: 12),
                mimeType: "public.utf8-plain-text"
            )
            let editableItem = ClipboardItem(
                type: .text, previewText: "hello", contentHash: "h1", byteSize: 5, deviceID: "t", sequenceNumber: 1
            )
            editableItem.blob = blob
            context.insert(editableItem)
            context.insert(blob)

            let secretBlob = ClipboardBlob(
                encryptedData: Data("4242".utf8), nonceData: Data(repeating: 2, count: 12),
                mimeType: "public.utf8-plain-text"
            )
            let secretItem = ClipboardItem(
                type: .text, previewText: "•••• 4242", sensitivity: .creditCard,
                contentHash: "h2", byteSize: 4, deviceID: "t", sequenceNumber: 2
            )
            secretItem.blob = secretBlob
            context.insert(secretItem)
            context.insert(secretBlob)
            try context.save()

            var editedIDs: [UUID] = []
            var actions = CardActions()
            actions.editText = { editedIDs.append($0.id) }

            let editableCard = try hostedCardElement(
                ClipboardCard(item: editableItem), container: container, actions: actions
            )
            let editAction = try #require(
                customActionNames(of: editableCard).first { $0.hasPrefix("Name:Edit Text\n") || $0 == "Edit Text" },
                "editable card should expose Edit Text custom action"
            )
            #expect(AXUIElementPerformAction(editableCard, editAction as CFString) == .success)
            #expect(editedIDs == [editableItem.id])

            let coveredCard = try hostedCardElement(
                ClipboardCard(item: editableItem, isPrivacyBlurred: true), container: container, actions: actions
            )
            #expect(
                !customActionNames(of: coveredCard).contains { $0.hasPrefix("Name:Edit Text\n") || $0 == "Edit Text" },
                "covered card must not expose Edit Text"
            )

            let maskedSecretCard = try hostedCardElement(
                ClipboardCard(item: secretItem), container: container, actions: actions
            )
            #expect(
                !customActionNames(of: maskedSecretCard)
                    .contains { $0.hasPrefix("Name:Edit Text\n") || $0 == "Edit Text" },
                "masked secret card must not expose Edit Text"
            )
        }

        private func hostedCardElement(
            _ card: ClipboardCard,
            container: ModelContainer,
            actions: CardActions
        ) throws
        -> AXUIElement {
            let view = card
                .environment(\.cardActions, actions)
                .defaultAppStorage(AppDefaults.store)
                .modelContainer(container)
                .frame(width: 220, height: 200)
            let hosting = SafeHostingView(pesto: view)
            let windowID = "test-card-\(UUID().uuidString)"
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 240, height: 220),
                styleMask: [.titled],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.identifier = NSUserInterfaceItemIdentifier(windowID)
            window.contentView = hosting
            window.orderBack(nil)
            window.displayIfNeeded()
            hosting.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            defer { window.close() }

            let axApp = AXUIElementCreateApplication(getpid())
            var windowsRef: CFTypeRef?
            _ = AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windowsRef)
            let axWindow = try #require((windowsRef as? [AXUIElement])?.first { axWin in
                var idRef: CFTypeRef?
                _ = AXUIElementCopyAttributeValue(axWin, kAXIdentifierAttribute as CFString, &idRef)
                return (idRef as? String) == windowID
            })
            return try #require(findAXElement(in: axWindow, identifier: AccessibilityID.card))
        }

        private func findAXElement(in root: AXUIElement, identifier: String) -> AXUIElement? {
            var idRef: CFTypeRef?
            _ = AXUIElementCopyAttributeValue(root, kAXIdentifierAttribute as CFString, &idRef)
            if (idRef as? String) == identifier { return root }
            var childrenRef: CFTypeRef?
            _ = AXUIElementCopyAttributeValue(root, kAXChildrenAttribute as CFString, &childrenRef)
            for child in (childrenRef as? [AXUIElement]) ?? [] {
                if let match = findAXElement(in: child, identifier: identifier) { return match }
            }
            return nil
        }

        private func customActionNames(of element: AXUIElement) -> [String] {
            var namesRef: CFArray?
            _ = AXUIElementCopyActionNames(element, &namesRef)
            return (namesRef as? [String]) ?? []
        }
    }
}
