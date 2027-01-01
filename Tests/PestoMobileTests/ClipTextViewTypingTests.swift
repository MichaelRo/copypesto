// SPDX-License-Identifier: MIT
import SwiftUI
import Testing
import UIKit
@testable import PestoMobile

@Suite("The text editor keeps what is typed while SwiftUI catches up")
@MainActor
struct ClipTextViewTypingTests {
    /// The model behind the binding, and the older value a refresh that is one keystroke behind still draws.
    @MainActor
    private final class Model {
        var text = ""
        var refreshedWith: String?

        var binding: Binding<String> {
            Binding(get: { self.refreshedWith ?? self.text }, set: { self.text = $0 })
        }
    }

    @MainActor
    private struct Editor {
        let model: Model
        let host: UIHostingController<ClipTextView>
        let window: UIWindow
        let view: UITextView

        /// Draws the editor again, as SwiftUI does, with the text the binding holds or with an older one.
        func refresh(with older: String? = nil) {
            model.refreshedWith = older
            host.rootView = ClipTextView(text: model.binding, highlights: true, identifier: "editor")
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            model.refreshedWith = nil
        }
    }

    private func textView(in view: UIView) -> UITextView? {
        (view as? UITextView) ?? view.subviews.lazy.compactMap(textView(in:)).first
    }

    private func makeEditor() async throws -> Editor {
        let scene = try await HostedScene.scene()
        let model = Model()
        let host = UIHostingController(
            rootView: ClipTextView(text: model.binding, highlights: true, identifier: "editor")
        )
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 375, height: 400)
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
        let view = try #require(textView(in: host.view))
        return Editor(model: model, host: host, window: window, view: view)
    }

    private func type(_ characters: String, in editor: Editor) {
        for character in characters {
            editor.view.insertText(String(character))
        }
    }

    private func nextTurn() async {
        await withCheckedContinuation { turn in
            DispatchQueue.main.async { turn.resume() }
        }
    }

    @Test("A refresh one keystroke behind neither takes the letter back nor moves the cursor")
    func whenARefreshIsOneKeystrokeBehind_thenTypingGoesOnAtTheEnd() async throws {
        let editor = try await makeEditor()
        type("Yes", in: editor)
        editor.refresh(with: "Ye")
        editor.refresh()
        await nextTurn()

        #expect(editor.view.text == "Yes")
        #expect(editor.view.selectedRange == NSRange(location: 3, length: 0))

        type("terday: {{input:Done}}", in: editor)
        #expect(editor.model.text == "Yesterday: {{input:Done}}")
        editor.window.isHidden = true
    }

    @Test("Text set from outside right after typing still replaces what is shown")
    func whenTheTextIsReplacedRightAfterTyping_thenTheEditorShowsTheNewText() async throws {
        let editor = try await makeEditor()
        type("Draft", in: editor)
        editor.model.text = "Reply starter"
        editor.refresh()
        await nextTurn()

        #expect(editor.view.text == "Reply starter")
        #expect(editor.model.text == "Reply starter")
        editor.window.isHidden = true
    }

    @Test("Text set back to what stood before the last keystroke is shown")
    func whenTheLastKeystrokeIsUndoneFromOutside_thenTheEditorShowsTheOlderText() async throws {
        let editor = try await makeEditor()
        type("Yes", in: editor)
        editor.refresh()
        editor.model.text = "Ye"
        editor.refresh()
        await nextTurn()

        #expect(editor.view.text == "Ye")
        editor.window.isHidden = true
    }
}
