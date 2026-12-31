// SPDX-License-Identifier: MIT
import XCTest

final class KeyboardNavigationTests: PestoUITestCase {
    func test_arrowKeysAndReturn_pasteTheFocusedCard() {
        launch()
        showOverlay()
        // The first card shows its detail popover after a short delay; keys must work with it open, too.
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))

        overlay.typeKey(.rightArrow, modifierFlags: [])
        overlay.typeKey(.return, modifierFlags: [])

        XCTAssertEqual(
            waitForPaste(count: 1),
            ["Team lunch is at 12:30 on Thursday, booked under Alex."],
            "Right then Return should paste the second-newest card"
        )
    }

    func test_hoveringAnotherCard_doesNotMoveKeyboardFocus() {
        launch()
        showOverlay()
        card(containing: "hello@example.com").hover()
        RunLoop.current.run(until: Date().addingTimeInterval(1))

        overlay.typeKey(.rightArrow, modifierFlags: [])
        overlay.typeKey(.return, modifierFlags: [])

        XCTAssertEqual(
            waitForPaste(count: 1),
            ["Team lunch is at 12:30 on Thursday, booked under Alex."],
            "the pointer resting on the third card must not decide where the arrow keys start"
        )
    }

    /// The grid's key monitor is app-wide. With the overlay still visible, typing in Settings was
    /// swallowed by the grid (letters became a search, Backspace opened a delete alert).
    func test_typingInSettings_isNotSwallowedByTheOverlayGrid() {
        launch()
        showOverlay()
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Privacy")).click()
        let field = settingsWindow.searchFields.firstMatch
        XCTAssertTrue(field.waitUntilExists(timeout: 5), "Settings has no search field")

        field.click()
        field.typeText("abc")

        XCTAssertEqual(field.value as? String, "abc", "keys typed in Settings must reach the field")
    }
}

/// Settings, New collection and Merge were unreachable from the keyboard while the
/// grid held focus (Tab was consumed and did nothing; unhandled Cmd-keys were silently swallowed).
final class ToolbarShortcutTests: PestoUITestCase {
    func test_cmdComma_opensSettingsFromTheGrid() {
        launch()
        showOverlay()

        overlay.typeKey(",", modifierFlags: .command)

        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
    }

    func test_cmdN_startsANewCollectionFromTheGrid() {
        launch()
        showOverlay()

        overlay.typeKey("n", modifierFlags: .command)

        XCTAssertTrue(element(AccessibilityID.collectionNameField).waitUntilExists(timeout: 5))
    }
}

final class SearchKeyboardTests: PestoUITestCase {
    /// There was no key that pasted a search result.
    func test_returnInSearch_pastesTheTopResult() {
        launch()
        showOverlay()
        element(AccessibilityID.searchButton).click()
        let field = element(AccessibilityID.searchField)
        XCTAssertTrue(field.waitUntilExists(timeout: 5))
        waitForAutoFillToSettle()
        app.typeText("Quarterly")
        XCTAssertTrue(card(containing: "Quarterly report draft").waitUntilExists(timeout: 5))

        app.typeKey(.return, modifierFlags: [])

        waitForNonExistence(overlay, timeout: 5, "Return in search must close the shelf")
        XCTAssertEqual(
            waitForPaste(count: 1).first?.hasPrefix("Quarterly report draft"),
            true,
            "Return in search must paste the top result"
        )
    }

    func test_downArrowInSearch_movesToTheNextResultAndReturnPastesIt() {
        launch()
        showOverlay()
        element(AccessibilityID.searchButton).click()
        XCTAssertTrue(element(AccessibilityID.searchField).waitUntilExists(timeout: 5))
        waitForAutoFillToSettle()
        app.typeText("pesto")
        XCTAssertTrue(card(containing: "Pesto keeps your clipboard history").waitUntilExists(timeout: 5))

        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.return, modifierFlags: [])

        XCTAssertEqual(
            waitForPaste(count: 1).first?.hasPrefix("Pesto keeps your clipboard history"),
            true,
            "two Downs then Return pastes the third result, the oldest of the three that mention pesto"
        )
    }

    func test_editShortcutsInSearchField_selectAllTwiceSelectsClips() {
        launch()
        showOverlay()
        element(AccessibilityID.searchButton).click()
        let field = element(AccessibilityID.searchField)
        XCTAssertTrue(field.waitUntilExists(timeout: 5))
        waitForAutoFillToSettle()
        app.typeText("pesto")
        XCTAssertEqual(field.value as? String, "pesto")

        // First ⌘A selects the text in the search field; second ⌘A selects all matching clips on the shelf.
        field.typeKey("a", modifierFlags: .command)
        field.typeKey("a", modifierFlags: .command)
        XCTAssertTrue(
            element(AccessibilityID.deleteSelectedButton).waitUntilExists(timeout: 5),
            "a second ⌘A with the search field's text selected must select the shown clips"
        )
    }

    func test_commandF_opensSearch_escapeClosesSearchThenShelf_andCommandCCopiesWithoutPasting() {
        launch()
        showOverlay()
        let first = cards.firstMatch
        XCTAssertTrue(first.waitUntilExists(timeout: 5))
        let firstLabel = first.label

        overlay.typeKey("c", modifierFlags: .command)
        XCTAssertTrue(overlay.exists, "⌘C must copy without closing the shelf")
        XCTAssertTrue(pastedTexts().isEmpty, "⌘C must not trigger paste")
        let board = NSPasteboard(name: NSPasteboard.Name("io.pesto.uitest.\(session)"))
        XCTAssertTrue(
            waitForCondition(timeout: 5) {
                let text = board.string(forType: .string) ?? ""
                return !text.isEmpty && firstLabel.contains(String(text.prefix(12)))
            },
            "⌘C should copy the focused clip to the pasteboard"
        )

        overlay.typeKey("f", modifierFlags: .command)
        let field = element(AccessibilityID.searchField)
        XCTAssertTrue(field.waitUntilExists(timeout: 5), "⌘F must open the search field")
        field.typeText("Quarterly")
        XCTAssertTrue(card(containing: "Quarterly report draft").waitUntilExists(timeout: 5))

        field.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(field, timeout: 5, "first Escape closes search")
        XCTAssertTrue(overlay.exists, "first Escape must leave the shelf open")

        overlay.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(overlay, timeout: 5, "second Escape closes the shelf")
    }
}
