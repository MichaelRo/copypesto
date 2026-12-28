// SPDX-License-Identifier: MIT
import XCTest

/// ADR 0016: the Clip window saves a title, note and tags as they are changed, Make Snippet… turns the
/// selected words into a question in place, and a snippet is edited in the same card.
final class ClipWindowUITests: PestoUITestCase {
    private var clipWindow: XCUIElement {
        app.windows.matching(identifier: AccessibilityID.textEditWindow).firstMatch
    }

    private func field(_ identifier: String) -> XCUIElement {
        clipWindow.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func button(_ identifier: String) -> XCUIElement {
        clipWindow.buttons.matching(identifier: identifier).firstMatch
    }

    private func focusCard(containing text: String) -> XCUIElement {
        let target = card(containing: text)
        XCTAssertTrue(target.waitForExistence(timeout: 10), "the clip \(text) is not on the shelf")
        target.click()
        return target
    }

    private func openWindowFromMenu(containing text: String) {
        let target = focusCard(containing: text)
        target.rightClick()
        let item = app.menuItems["Show Details"]
        XCTAssertTrue(item.waitForExistence(timeout: 5), "the card's menu has no Show Details")
        item.click()
        XCTAssertTrue(clipWindow.waitForExistence(timeout: 10), "the Clip window did not open")
    }

    private func closeWindow() {
        clipWindow.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(clipWindow, timeout: 5, "Esc should close the Clip window")
    }

    private func type(_ text: String, into identifier: String) {
        let target = field(identifier)
        XCTAssertTrue(target.waitForExistence(timeout: 5), "no \(identifier) in the Clip window")
        target.click()
        target.typeText(text)
    }

    func test_whenATitleIsTypedAndFocusMovesAway_thenTheCardShowsItAfterClosing() {
        let text = "Window title clip"
        launch()
        copyToClipboard(text)
        showOverlay()
        _ = focusCard(containing: text)
        overlay.typeKey("i", modifierFlags: .command)
        XCTAssertTrue(clipWindow.waitForExistence(timeout: 10), "⌘I did not open the Clip window")

        type("Gate code", into: AccessibilityID.clipInspectorTitle)
        field(AccessibilityID.clipInspectorNote).click()
        closeWindow()

        showOverlay()
        let titled = cards.matching(NSPredicate(format: "label CONTAINS %@ AND value CONTAINS %@", text, "Gate code"))
        XCTAssertTrue(titled.firstMatch.waitForExistence(timeout: 10), "the card does not show the typed title")
    }

    func test_whenANoteAndATagAreAdded_thenReopeningTheWindowShowsThem() {
        let text = "Window note clip"
        launch()
        copyToClipboard(text)
        showOverlay()
        openWindowFromMenu(containing: text)

        type("Ask Dana first", into: AccessibilityID.clipInspectorNote)
        type("gate\r", into: AccessibilityID.clipInspectorTagField)
        closeWindow()

        showOverlay()
        openWindowFromMenu(containing: text)
        let note = field(AccessibilityID.clipInspectorNote)
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertEqual(note.value as? String, "Ask Dana first", "the note was not kept")
        let tag = clipWindow.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Tag gate")
        ).firstMatch
        XCTAssertTrue(tag.waitForExistence(timeout: 5), "the tag was not kept")
        closeWindow()

        relaunch()
        showOverlay()
        openWindowFromMenu(containing: text)
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertEqual(note.value as? String, "Ask Dana first", "note must survive relaunch")
        XCTAssertTrue(tag.waitForExistence(timeout: 5), "tag must survive relaunch")
        tag.click()
        let removeTag = app.menuItems["Remove Tag"].firstMatch
        XCTAssertTrue(removeTag.waitUntilExists(timeout: 5), "Remove Tag menu item missing")
        removeTag.click()
        waitForNonExistence(tag, timeout: 5, "Remove Tag should remove the tag chip")
    }

    private func selectAllText() -> XCUIElement {
        let text = field(AccessibilityID.textEditor)
        XCTAssertTrue(text.waitForExistence(timeout: 5), "the Clip window has no text")
        text.click()
        text.typeKey("a", modifierFlags: .command)
        return text
    }

    func test_whenMakeSnippetIsPressedOnSelectedWords_thenTheClipIsASnippetInPlaceAndCommandZTakesItBack() {
        let original = "Dear team plain"
        launch()
        copyToClipboard(original)
        showOverlay()
        openWindowFromMenu(containing: original)

        _ = selectAllText()
        let make = button(AccessibilityID.clipInspectorMakeSnippet)
        XCTAssertTrue(make.waitForExistence(timeout: 5), "no Make Snippet button")
        make.click()

        XCTAssertTrue(
            field(AccessibilityID.clipWindowQuestions).waitForExistence(timeout: 10),
            "the questions did not appear under the card"
        )
        XCTAssertTrue(button(AccessibilityID.clipCardInsertMenu).exists, "the foot did not turn into Insert")
        XCTAssertTrue(clipWindow.exists, "Make Snippet closed the window")
        let editorText = (clipWindow.textViews.firstMatch.value as? String) ?? ""
        let questionName: String = {
            guard let start = editorText.range(of: "{{input:") else { return "question" }
            let rest = editorText[start.upperBound...]
            let end = rest.firstIndex { $0 == " " || $0 == "}" } ?? rest.endIndex
            let name = String(rest[..<end])
            return name.isEmpty ? "question" : name
        }()
        capture("clip-window-snippet")
        closeWindow()

        showOverlay()
        let snippet = card(containing: questionName)
        XCTAssertTrue(
            snippet.waitForExistence(timeout: 10),
            "the snippet card (\(questionName)) is not on the shelf"
        )
        XCTAssertTrue(
            (snippet.label + " " + (snippet.value as? String ?? "")).contains("pinned"),
            "the snippet is not pinned: \(snippet.label) / \(String(describing: snippet.value))"
        )
        XCTAssertEqual(
            cardCount(containing: original),
            0,
            "the clip became the snippet; no plain copy is left beside it"
        )

        overlay.typeKey("z", modifierFlags: .command)
        let restored = card(containing: original)
        XCTAssertTrue(restored.waitForExistence(timeout: 5), "⌘Z did not bring the plain text back")
        XCTAssertEqual(cardCount(containing: questionName), 0, "the snippet stayed after ⌘Z")
    }

    func test_whenTheLastQuestionIsTypedAway_thenItSavesAndTheNoteOffersUndo() {
        let original = "Thanks for the call"
        launch()
        copyToClipboard(original)
        showOverlay()
        openWindowFromMenu(containing: original)

        let text = selectAllText()
        text.typeKey("/", modifierFlags: [.command, .option])
        XCTAssertTrue(
            field(AccessibilityID.clipWindowQuestions).waitForExistence(timeout: 10), "⌥⌘/ made no question"
        )
        text.typeKey("a", modifierFlags: .command)
        text.typeText("Thanks for the chat")
        type("", into: AccessibilityID.clipInspectorTitle)

        XCTAssertTrue(
            field(AccessibilityID.snippetNote).waitForExistence(timeout: 10),
            "leaving the text should save it and say it is no longer a snippet"
        )
        XCTAssertFalse(field(AccessibilityID.textEditMessage).exists, "removing the last question is not an error")
        XCTAssertTrue(clipWindow.exists)
        field(AccessibilityID.snippetNote).coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).click()
        XCTAssertTrue(
            field(AccessibilityID.clipWindowQuestions).waitForExistence(timeout: 5),
            "Undo in snippetNote should restore the question"
        )
    }
}
