// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// A text clip made a snippet under its card in the detail (ADR 0120), then filled in: Return in a one-line field
/// copies, as the Mac prompt and AutoFill do (`docs/design/search-and-return.md`).
@MainActor
final class SnippetFillUITests: MobileUITestCase {
    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pass")
    }

    func test_whenMadeSnippetIsFilledAndReturnIsPressed_thenTheSheetCopiesAndCloses() {
        let app = launch()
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
        element(MobileAccessibilityID.clipDetailDone, in: app).tap()

        let snippet = card(containing: "{{input:", in: app)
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
        let app = launch()
        let target = card(containing: "Packing list", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
        openDetail(of: target, in: app)
        let makeSnippet = element(MobileAccessibilityID.makeSnippetButton, in: app)
        XCTAssertTrue(makeSnippet.waitForExistence(timeout: timeout))
        makeSnippet.tap()
        let name = app.textFields.matching(NSPredicate(format: "value == %@", "question")).firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: timeout))
        name.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        name.typeText("zzz")

        element(MobileAccessibilityID.clipDetailDone, in: app).tap()

        XCTAssertTrue(card(containing: "zzz", in: app).waitForExistence(timeout: timeout), "the new name was saved")
    }
}
