// SPDX-License-Identifier: MIT
import XCTest

/// Automates the Mac snippet fill-in prompt hand check (`docs/testing.md`): creating a snippet with a fill-in field,
/// pasting it so `FillInPromptPanel` opens, typing a value and confirming to paste, and pressing Escape to cancel
/// without pasting.
final class FillInPromptUITests: PestoUITestCase {
    private func createFillInSnippet(title: String, body: String) {
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Snippets")).click()

        let add = settingsWindow.buttons["Add Snippet"].firstMatch
        XCTAssertTrue(add.waitUntilExists(timeout: 5))
        add.click()

        let titleField = element(AccessibilityID.snippetNameField)
        XCTAssertTrue(titleField.waitUntilExists(timeout: 5))
        titleField.click()
        titleField.typeText(title)

        let bodyField = element(AccessibilityID.snippetTextEditor)
        XCTAssertTrue(bodyField.waitUntilExists(timeout: 5))
        bodyField.click()
        bodyField.typeText(body)

        let save = element(AccessibilityID.snippetSaveButton)
        XCTAssertTrue(save.waitUntilExists(timeout: 5))
        let enabled = NSPredicate(format: "isEnabled == true")
        wait(for: [XCTNSPredicateExpectation(predicate: enabled, object: save)], timeout: 5)
        save.click()
        waitForNonExistence(save, timeout: 5, "snippet sheet should close after saving")

        settingsWindow.typeKey("w", modifierFlags: .command)
    }

    func test_whenPastingFillInSnippet_thenPromptExpandsOnConfirmAndCancelsOnEscape() {
        launch()
        createFillInSnippet(title: "Greeting", body: "Hello {{input:Name}}")

        showOverlay()

        let greeting = card(containing: "Hello")
        XCTAssertTrue(greeting.waitUntilExists(timeout: 5), "the new fill-in snippet should appear")
        greeting.click()
        overlay.typeKey(.return, modifierFlags: [])

        let pasteButton = element(AccessibilityID.fillInPasteButton)
        XCTAssertTrue(pasteButton.waitUntilExists(timeout: 8), "fill-in prompt should open on paste")
        let nameField = app.windows["Fill in snippet"].textFields.firstMatch
        XCTAssertTrue(nameField.waitUntilExists(timeout: 5))
        nameField.click()
        nameField.typeText("Maya")
        pasteButton.click()

        let pasted = waitForPaste(count: 1)
        XCTAssertEqual(pasted.first, "Hello Maya")

        // Cancel with Escape: no second paste should happen.
        showOverlay()
        let greetingAgain = card(containing: "Hello")
        XCTAssertTrue(greetingAgain.waitUntilExists(timeout: 5))
        greetingAgain.click()
        overlay.typeKey(.return, modifierFlags: [])

        XCTAssertTrue(pasteButton.waitUntilExists(timeout: 8), "fill-in prompt should open again")
        app.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(pasteButton, timeout: 5, "Escape should dismiss the fill-in prompt")
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        XCTAssertEqual(pastedTexts().count, 1, "cancelling the fill-in prompt must paste nothing")
    }

    func test_multiPlaceholderSnippet_submitsWithReturnAndAddsNoDuplicateClip() {
        launch()
        createFillInSnippet(title: "Intro", body: "Hi {{input:Name}} from {{input:City}}")

        showOverlay()
        let beforeCount = cards.count
        let intro = card(containing: "Hi Name from City")
        XCTAssertTrue(intro.waitUntilExists(timeout: 5))
        intro.click()
        overlay.typeKey(.return, modifierFlags: [])

        let promptWindow = app.windows["Fill in snippet"]
        XCTAssertTrue(promptWindow.waitUntilExists(timeout: 8))
        let firstField = promptWindow.textFields.element(boundBy: 0)
        XCTAssertTrue(firstField.waitUntilExists(timeout: 5))
        firstField.click()
        firstField.typeText("Dana")
        firstField.typeKey(.tab, modifierFlags: [])
        app.typeText("Tel Aviv\r")

        XCTAssertEqual(waitForPaste(count: 1), ["Hi Dana from Tel Aviv"])
        waitForNonExistence(promptWindow, timeout: 5, "Return in the fill-in prompt should submit and close")

        showOverlay()
        XCTAssertEqual(cards.count, beforeCount, "pasting a filled snippet must not create a duplicate clip")
    }
}
