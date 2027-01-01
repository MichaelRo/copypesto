// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// A text clip made a snippet under its card in the detail (ADR 0016), then filled in: Return in a one-line field
/// copies, as the Mac prompt and AutoFill do (`docs/design/search-and-return.md`).
@MainActor
final class SnippetFillUITests: MobileUITestCase {
    private func arrangePadInspectorSideBySideIfNeeded() {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
    }

    private func waitForKeyboardFocus(on field: XCUIElement, timeout: TimeInterval) -> Bool {
        let focused = NSPredicate(format: "hasKeyboardFocus == true")
        return XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: focused, object: field)],
            timeout: timeout
        ) == .completed
    }

    private func focusTextField(_ field: XCUIElement, in app: XCUIApplication) {
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        if !waitForKeyboardFocus(on: field, timeout: 2) {
            field.tap()
            XCTAssertTrue(
                waitForKeyboardFocus(on: field, timeout: timeout),
                "expected the field itself to hold keyboard focus before typing"
            )
        }
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: timeout))
    }

    func test_whenMadeSnippetIsFilledAndReturnIsPressed_thenTheSheetCopiesAndCloses() {
        arrangePadInspectorSideBySideIfNeeded()
        let app = launch(environment: Self.copiesOnTap)
        waitForSeededClips(in: app)
        let newNote = element(MobileAccessibilityID.newNoteButton, in: app)
        XCTAssertTrue(newNote.waitForExistence(timeout: timeout))
        newNote.tap()
        let note = app.textViews.firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: timeout))
        note.tap()
        note.typeText("Your table is ready, ")
        app.buttons["Save"].firstMatch.tap()

        let draft = card(containing: "Your table is ready", in: app)
        XCTAssertTrue(draft.waitForExistence(timeout: timeout))
        openDetail(of: draft, in: app)
        let makeSnippet = element(MobileAccessibilityID.makeSnippetButton, in: app)
        XCTAssertTrue(makeSnippet.waitForExistence(timeout: timeout), "Make Snippet sits under the card")
        makeSnippet.tap()
        XCTAssertTrue(
            element(MobileAccessibilityID.snippetQuestions, in: app).waitForExistence(timeout: timeout),
            "the question it made shows under the card"
        )
        if UIDevice.current.userInterfaceIdiom == .phone {
            element(MobileAccessibilityID.clipDetailDone, in: app).tap()
        }

        let snippet = card(containing: "Your table is ready", in: app)
        XCTAssertTrue(snippet.waitForExistence(timeout: timeout), "the clip itself became the snippet")
        let copies = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Your table is ready"))
        XCTAssertEqual(copies.count, 1, "the clip itself became the snippet; no copy of the old text is left")
        snippet.tap()
        let sheet = element(MobileAccessibilityID.snippetFillSheet, in: app)
        XCTAssertTrue(sheet.waitForExistence(timeout: timeout))
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        field.typeText("Ana\n")

        XCTAssertTrue(sheet.waitForNonExistence(timeout: timeout), "Return in a one-line field copies and closes")
    }

    func test_whenDoneIsTappedWhileAQuestionIsBeingRenamed_thenTheNameIsKept() {
        arrangePadInspectorSideBySideIfNeeded()
        let app = launch()
        waitForSeededClips(in: app)
        let target = card(containing: "Packing list", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
        openDetail(of: target, in: app)
        let makeSnippet = element(MobileAccessibilityID.makeSnippetButton, in: app)
        XCTAssertTrue(makeSnippet.waitForExistence(timeout: timeout))
        makeSnippet.tap()
        let name = element(MobileAccessibilityID.snippetQuestions, in: app).textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: timeout))
        focusTextField(name, in: app)
        name.typeText("zzz")
        if UIDevice.current.userInterfaceIdiom == .phone {
            element(MobileAccessibilityID.clipDetailDone, in: app).tap()
        } else {
            app.searchFields.firstMatch.tap()
        }

        XCTAssertTrue(card(containing: "zzz", in: app).waitForExistence(timeout: timeout), "the new name was saved")
    }
}
