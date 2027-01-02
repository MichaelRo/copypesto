// SPDX-License-Identifier: MIT
import AppKit
import XCTest

/// A stack pastes its first clip when the shelf closes and then one clip for each ⌘V the person presses (ADR 0009):
/// Pesto makes the next clip ready on the pasteboard. The key monitor is not installed under test, so
/// `UITestCommand.stackUserPaste` stands in for the person's ⌘V.
final class StackPasteTests: PestoUITestCase {
    private func boardText() -> String? {
        NSPasteboard(name: NSPasteboard.Name("io.pesto.uitest.\(session)")).string(forType: .string)
    }

    private func waitForBoard(toDifferFrom previous: String, timeout: TimeInterval = 8) -> String? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let text = boardText(), text != previous, !text.isEmpty { return text }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return nil
    }

    private func selectFirstThreeCards() {
        overlay.typeKey(.space, modifierFlags: [])
        overlay.typeKey(.rightArrow, modifierFlags: [])
        overlay.typeKey(.space, modifierFlags: [])
        overlay.typeKey(.rightArrow, modifierFlags: [])
        overlay.typeKey(.space, modifierFlags: [])
    }

    func test_stack_pastesTheFirstClip_thenMakesEachNextOneReady() throws {
        launch()
        showOverlay()
        selectFirstThreeCards()

        element(AccessibilityID.pasteOneByOneButton).click()

        let pasted = waitForPaste(count: 1)
        let first = try XCTUnwrap(pasted.first, "the stack did not paste its first clip when the shelf closed")
        XCTAssertTrue(
            app.staticTexts["Pasting 2/3"].waitUntilExists(timeout: 8),
            "the HUD should say which clip is next"
        )
        let second = try XCTUnwrap(waitForBoard(toDifferFrom: first), "the second clip was not made ready")

        send(.stackUserPaste)
        let third = try XCTUnwrap(waitForBoard(toDifferFrom: second), "the third clip was not made ready")
        XCTAssertNotEqual(third, first)
        XCTAssertTrue(app.staticTexts["Pasting 3/3"].waitUntilExists(timeout: 8))

        send(.stackUserPaste)
        XCTAssertTrue(
            app.staticTexts["All pasted"].waitUntilExists(timeout: 8),
            "the last ⌘V should finish the stack"
        )
        XCTAssertEqual(pastedTexts().count, 1, "only the first clip is pasted by Pesto itself")
    }

    func test_stack_whenPickedFromRightToLeft_thenPastesInPickOrder() {
        launch()
        let clips = ["first copied", "second copied", "third copied"]
        showOverlay()
        for clip in clips {
            copyToClipboard(clip)
            _ = waitForCapture(containing: clip)
        }
        overlay.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(overlay, timeout: 5, "the shelf closes")
        showOverlay()
        XCTAssertTrue(
            waitForCondition { self.cards.element(boundBy: 0).label.contains("third copied") },
            "the newest copy stands first"
        )
        overlay.typeKey(.rightArrow, modifierFlags: [])
        overlay.typeKey(.rightArrow, modifierFlags: [])
        overlay.typeKey(.space, modifierFlags: [])
        overlay.typeKey(.leftArrow, modifierFlags: [])
        overlay.typeKey(.space, modifierFlags: [])
        overlay.typeKey(.leftArrow, modifierFlags: [])
        overlay.typeKey(.space, modifierFlags: [])
        for (place, number) in [(2, 1), (1, 2), (0, 3)] {
            XCTAssertTrue(
                waitForCondition {
                    (self.cards.element(boundBy: place).value as? String)?.contains("number \(number)") == true
                },
                "the card at \(place) shows when it is pasted"
            )
        }

        element(AccessibilityID.pasteOneByOneButton).click()

        XCTAssertEqual(waitForPaste(count: 1), ["first copied"])
        XCTAssertEqual(waitForBoard(toDifferFrom: "first copied"), "second copied")
        send(.stackUserPaste)
        XCTAssertEqual(waitForBoard(toDifferFrom: "second copied"), "third copied")
    }

    func test_cancelOnTheHUD_endsTheStack() {
        launch()
        showOverlay()
        selectFirstThreeCards()
        element(AccessibilityID.pasteOneByOneButton).click()
        XCTAssertTrue(app.staticTexts["Pasting 2/3"].waitUntilExists(timeout: 8))

        element(AccessibilityID.stackCancelButton).click()

        waitForNonExistence(app.staticTexts["Pasting 2/3"], timeout: 5, "Cancel should dismiss the stack HUD")
    }

    func test_stack_thenAdvanceKey_recordsTabAfterEachNonFinalClip_andNotAfterLast() throws {
        launch()
        showOverlay()
        selectFirstThreeCards()
        element(AccessibilityID.pasteOneByOneButton).click()
        XCTAssertTrue(app.staticTexts["Pasting 2/3"].waitUntilExists(timeout: 8))

        let menu = element(AccessibilityID.stackAdvanceKeyMenu)
        XCTAssertTrue(menu.waitUntilExists(timeout: 5), "stack HUD should show Then menu")
        menu.click()
        let tabItem = app.menuItems["Tab"].firstMatch
        XCTAssertTrue(tabItem.waitUntilExists(timeout: 5))
        tabItem.click()

        send(.stackUserPaste)
        XCTAssertTrue(app.staticTexts["Pasting 3/3"].waitUntilExists(timeout: 8))
        send(.stackUserPaste)
        XCTAssertTrue(app.staticTexts["All pasted"].waitUntilExists(timeout: 8))

        let logURL = workDirectory.appendingPathComponent("stack-advance-keys.log")
        let logText = try String(contentsOf: logURL, encoding: .utf8)
        let keys = logText.split(separator: "\n").map(String.init)
        XCTAssertEqual(keys, ["tab"], "Tab should be posted after clip 2/3 and never after the final clip 3/3")
    }

    func test_stack_whenContentsAreHidden_thenHUDShowsContentsHidden() {
        launch()
        send(.toggleHideContents)
        showOverlay()
        selectFirstThreeCards()
        element(AccessibilityID.pasteOneByOneButton).click()

        XCTAssertTrue(app.staticTexts["Pasting 2/3"].waitUntilExists(timeout: 8))
        XCTAssertTrue(
            app.staticTexts["Contents hidden"].waitUntilExists(timeout: 8),
            "when contents are hidden, the stack HUD must show Contents hidden instead of the next clip preview"
        )
    }
}
