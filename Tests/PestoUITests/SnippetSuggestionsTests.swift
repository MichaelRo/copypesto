// SPDX-License-Identifier: MIT
import XCTest

/// Settings → Snippets: a snippet needs a placeholder, and starters offer templates to begin with.
final class SnippetSuggestionsTests: PestoUITestCase {
    private func openSnippets() {
        launch()
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Snippets")).click()
    }

    func test_aStarter_isAddedAsASnippet_andLeavesTheStarters() {
        openSnippets()
        let add = element(AccessibilityID.addSnippetStarter("stand-up"))
        XCTAssertTrue(add.waitUntilExists(timeout: 10), "no starter snippets")
        capture("settings-snippets-starters", of: settingsWindow)

        add.click()

        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: add)
        waitForExpectations(timeout: 8)
        XCTAssertTrue(
            settingsWindow.staticTexts.matching(NSPredicate(format: "value BEGINSWITH 'Stand-up'")).firstMatch
                .waitUntilExists(timeout: 5),
            "the snippet is not listed"
        )
    }

    func test_questions_showAsFieldChips_andANewSnippetCanClaimAShortcut() {
        openSnippets()
        settingsWindow.buttons["Add Snippet"].click()
        let editor = element(AccessibilityID.snippetTextEditor)
        XCTAssertTrue(editor.waitUntilExists(timeout: 5))
        editor.click()
        editor.typeText(#"Hi {{input:Name}}, thanks for {{input:Topic default="your note"}}!"#)

        let firstQuestion = element(AccessibilityID.snippetQuestionName)
        capture("settings-snippet-fields-top", of: settingsWindow)
        settingsWindow.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -500)
        XCTAssertTrue(firstQuestion.waitUntilExists(timeout: 5), "no row for the first question")
        capture("settings-snippet-fields", of: settingsWindow)
        let shortcut = settingsWindow.checkBoxes.matching(NSPredicate(format: "label BEGINSWITH 'Also paste it with'"))
        XCTAssertTrue(shortcut.firstMatch.waitUntilExists(timeout: 5), "no shortcut checkbox")
    }

    func test_text_withNoPlaceholder_cannotBeSaved_untilOneIsInserted() {
        openSnippets()
        settingsWindow.buttons["Add Snippet"].click()
        let editor = element(AccessibilityID.snippetTextEditor)
        XCTAssertTrue(editor.waitUntilExists(timeout: 5))
        editor.click()
        editor.typeText("Best regards")

        XCTAssertTrue(element(AccessibilityID.snippetNeedsPlaceholder).waitUntilExists(timeout: 5))
        XCTAssertFalse(element(AccessibilityID.snippetSaveButton).isEnabled)
        capture("settings-snippet-needs-placeholder", of: settingsWindow)

        settingsWindow.buttons["Fill From Mac\u{2026}"].click()
        let dateItem = app.menuItems.matching(NSPredicate(format: "title BEGINSWITH '{{date}}'")).firstMatch
        XCTAssertTrue(dateItem.waitUntilExists(timeout: 5), "Fill From Mac offers no {{date}}")
        dateItem.click()

        XCTAssertTrue(element(AccessibilityID.snippetSaveButton).waitUntilExists(timeout: 5))
        expectation(
            for: NSPredicate(format: "isEnabled == true"),
            evaluatedWith: element(AccessibilityID.snippetSaveButton)
        )
        waitForExpectations(timeout: 5)
    }

    /// Edit… opens the snippet's Clip window in front of Settings, which stays open and lists the change (ADR 0120).
    func test_aSnippet_isEditedInItsClipWindow_andTheListShowsTheChange() {
        openSnippets()
        let add = element(AccessibilityID.addSnippetStarter("stand-up"))
        XCTAssertTrue(add.waitUntilExists(timeout: 10))
        add.click()
        let edit = element(AccessibilityID.editSnippetButton)
        XCTAssertTrue(edit.waitUntilExists(timeout: 8), "a snippet in the list should offer Edit")

        edit.click()
        let clipWindow = app.windows.matching(identifier: AccessibilityID.textEditWindow).firstMatch
        XCTAssertTrue(clipWindow.waitUntilExists(timeout: 10), "Edit did not open the Clip window")
        XCTAssertTrue(settingsWindow.exists, "Settings should stay open behind the Clip window")
        let text = clipWindow.descendants(matching: .any).matching(identifier: AccessibilityID.textEditor).firstMatch
        XCTAssertTrue(text.waitUntilExists(timeout: 5))
        text.click()
        text.typeKey("a", modifierFlags: .command)
        text.typeText("Updated: {{date}} {{cursor}}done")
        capture("clip-window-snippet-from-settings", of: clipWindow)
        clipWindow.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(clipWindow, timeout: 5, "Esc should close the Clip window")

        XCTAssertTrue(
            settingsWindow.staticTexts.matching(NSPredicate(format: "value BEGINSWITH 'Updated'")).firstMatch
                .waitUntilExists(timeout: 8),
            "the edited text is not listed"
        )
    }

    func test_deletingASnippet_asksFirst() {
        openSnippets()
        let add = element(AccessibilityID.addSnippetStarter("stand-up"))
        XCTAssertTrue(add.waitUntilExists(timeout: 10))
        add.click()
        let delete = element(AccessibilityID.deleteSnippetButton)
        XCTAssertTrue(delete.waitUntilExists(timeout: 8))

        delete.click()
        XCTAssertTrue(element(AccessibilityID.deleteSnippetConfirmButton).waitUntilExists(timeout: 5))
        element(AccessibilityID.deleteSnippetConfirmButton).click()

        waitForNonExistence(delete, timeout: 8, "confirming should remove the snippet")
    }
}
