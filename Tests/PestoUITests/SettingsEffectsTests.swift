// SPDX-License-Identifier: MIT
import XCTest

/// Settings that change what the user sees or does, driven through the real app.
final class SettingsEffectsTests: PestoUITestCase {
    private func firstCardWidth(cardSize: String?) -> CGFloat {
        launch(defaults: ["hasOnboarded": "true"].merging(cardSize.map { ["cardSize": $0] } ?? [:]) { _, new in new })
        showOverlay()
        let card = cards.firstMatch
        XCTAssertTrue(card.waitUntilExists(timeout: 5))
        return card.frame.width
    }

    func test_compactCardSize_makesNarrowerCardsThanLarge() {
        let compact = firstCardWidth(cardSize: "compact")
        XCTAssertEqual(compact, 160, accuracy: 4, "compact cards should be 160 pt wide")
    }

    func test_largeCardSize_makesLargeCards() {
        let large = firstCardWidth(cardSize: "large")
        XCTAssertEqual(large, 200, accuracy: 4, "large cards should be 200 pt wide")
    }

    func test_aCustomCardWidth_setsTheCardsAndKeepsThemReadable() {
        launch(defaults: ["hasOnboarded": "true", "cardWidth": "150"])
        showOverlay()
        let narrow = cards.firstMatch
        XCTAssertTrue(narrow.waitUntilExists(timeout: 5))
        XCTAssertEqual(narrow.frame.width, 150, accuracy: 4)
        capture("cards-narrowest", of: overlay)
    }

    func test_theWidthSlider_showsTheStoredWidth() {
        launch(defaults: ["hasOnboarded": "true", "cardWidth": "170"])
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Appearance")).click()

        let slider = element(AccessibilityID.settingsChoice("cardWidth", "slider"))
        XCTAssertTrue(slider.waitUntilExists(timeout: 5), "no width slider in Appearance")
        XCTAssertEqual(slider.normalizedSliderPosition, (170 - 160) / 80.0, accuracy: 0.03)
        capture("settings-card-width-slider", of: settingsWindow)
    }

    func test_pinnedWindow_pastesOnTapWhenAutoPasteIsOn() {
        launch(defaults: ["hasOnboarded": "true", "pinnedWindowAutoPaste": "true"])
        send(.togglePinnedWindow)
        XCTAssertTrue(element(AccessibilityID.pinnedPanel).waitUntilExists(timeout: 10))
        let target = card(containing: "Quarterly report draft")
        XCTAssertTrue(target.waitUntilExists(timeout: 10))

        target.click()

        XCTAssertEqual(waitForPaste(count: 1), ["Quarterly report draft — final review pending."])
    }

    func test_pinnedWindow_onlyCopiesOnTapWhenAutoPasteIsOff() {
        launch(defaults: ["hasOnboarded": "true", "pinnedWindowAutoPaste": "false"])
        send(.togglePinnedWindow)
        XCTAssertTrue(element(AccessibilityID.pinnedPanel).waitUntilExists(timeout: 10))
        let target = card(containing: "Quarterly report draft")
        XCTAssertTrue(target.waitUntilExists(timeout: 10))

        target.click()
        RunLoop.current.run(until: Date().addingTimeInterval(2))

        XCTAssertEqual(pastedTexts(), [], "with auto-paste off a tap must not paste")
    }

    /// The context menu's Copy went through `NSApp.delegate as? AppDelegate`, which is nil in a SwiftUI app, so it
    /// silently did nothing.
    func test_contextMenuCopy_putsTheCardOnTheClipboard() {
        launch()
        showOverlay()
        let target = card(containing: "Team lunch")
        XCTAssertTrue(target.waitUntilExists(timeout: 5))

        target.rightClick()
        let cardMenu = app.menus.containing(.menuItem, identifier: "Mark as Sensitive").firstMatch
        if !cardMenu.waitUntilExists(timeout: 2) {
            target.rightClick()
        }
        XCTAssertTrue(cardMenu.waitUntilExists(timeout: 5), "the card's context menu did not open")
        cardMenu.menuItems["Copy"].firstMatch.click()

        let board = NSPasteboard(name: NSPasteboard.Name("io.pesto.uitest.\(session)"))
        let deadline = Date().addingTimeInterval(5)
        while board.string(forType: .string) != "Team lunch is at 12:30 on Thursday, booked under Alex.",
              Date() < deadline
        {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTAssertEqual(board.string(forType: .string), "Team lunch is at 12:30 on Thursday, booked under Alex.")
    }

    /// Paste as Plain Text sits in the card menu itself, not only inside Paste As…, and pastes the clip's text.
    func test_contextMenuPasteAsPlainText_pastesTheCard() {
        launch()
        showOverlay()
        let target = card(containing: "Team lunch")
        XCTAssertTrue(target.waitUntilExists(timeout: 5))

        target.rightClick()
        let cardMenu = app.menus.containing(.menuItem, identifier: "Mark as Sensitive").firstMatch
        if !cardMenu.waitUntilExists(timeout: 2) {
            target.rightClick()
        }
        XCTAssertTrue(cardMenu.waitUntilExists(timeout: 5), "the card's context menu did not open")
        let item = cardMenu.menuItems["Paste as Plain Text"].firstMatch
        XCTAssertTrue(item.exists, "no top-level Paste as Plain Text item")
        item.click()

        XCTAssertEqual(
            waitForPaste(count: 1), ["Team lunch is at 12:30 on Thursday, booked under Alex."]
        )
    }

    /// A plain Paste sits first in the card menu, with Paste as Plain Text, Copy and Quick Look, and pastes the clip.
    func test_contextMenuPaste_isFirstAndPastesTheCard() {
        launch()
        showOverlay()
        let target = card(containing: "Team lunch")
        XCTAssertTrue(target.waitUntilExists(timeout: 5))

        target.rightClick()
        let cardMenu = app.menus.containing(.menuItem, identifier: "Mark as Sensitive").firstMatch
        if !cardMenu.waitUntilExists(timeout: 2) {
            target.rightClick()
        }
        XCTAssertTrue(cardMenu.waitUntilExists(timeout: 5), "the card's context menu did not open")
        let named = cardMenu.menuItems.allElementsBoundByIndex.map(\.title).filter { !$0.isEmpty }
        let pasteIdx = named.firstIndex { $0 == "Paste" || $0.hasPrefix("Paste, ") }
        let plainIdx = named.firstIndex(of: "Paste as Plain Text")
        let copyIdx = named.firstIndex(of: "Copy")
        let pasteAsIdx = named.firstIndex(of: "Paste As")
        XCTAssertEqual(pasteIdx, 0, "Paste must be first in the card menu (got \(named.prefix(6)))")
        XCTAssertNotNil(plainIdx)
        XCTAssertNotNil(copyIdx)
        XCTAssertNotNil(pasteAsIdx)
        if let pasteIdx, let plainIdx, let copyIdx, let pasteAsIdx {
            XCTAssertLessThan(pasteIdx, plainIdx)
            XCTAssertLessThan(plainIdx, copyIdx)
            XCTAssertLessThan(copyIdx, pasteAsIdx)
        }
        XCTAssertTrue(named.contains("Quick Look"), "Quick Look stays in the card menu (ADR 0015)")
        cardMenu.menuItems.matching(
            NSPredicate(format: "title == 'Paste' OR title BEGINSWITH 'Paste, '")
        ).firstMatch.click()

        XCTAssertEqual(
            waitForPaste(count: 1), ["Team lunch is at 12:30 on Thursday, booked under Alex."]
        )
    }

    /// Paste As keeps common case transforms flat while grouping escaping and lines into tidy submenus.
    func test_contextMenuPasteAs_keepsCaseFlatAndGroupsEscaping() {
        launch()
        showOverlay()
        let target = card(containing: "Team lunch")
        XCTAssertTrue(target.waitUntilExists(timeout: 5))

        target.rightClick()
        let cardMenu = app.menus.containing(.menuItem, identifier: "Mark as Sensitive").firstMatch
        if !cardMenu.waitUntilExists(timeout: 2) {
            target.rightClick()
        }
        XCTAssertTrue(cardMenu.waitUntilExists(timeout: 5), "the card's context menu did not open")

        let pasteAs = cardMenu.menuItems["Paste As"].firstMatch
        XCTAssertTrue(pasteAs.waitUntilExists(timeout: 3), "no Paste As menu item")
        pasteAs.hover()

        let uppercase = pasteAs.menuItems["UPPERCASE"].firstMatch
        XCTAssertTrue(uppercase.waitUntilExists(timeout: 3), "UPPERCASE must stay at the top level of Paste As")
        let escaping = pasteAs.menuItems["Escape and Unescape"].firstMatch
        XCTAssertTrue(escaping.waitUntilExists(timeout: 3), "no Escape and Unescape submenu")
        escaping.hover()

        let jsonEscape = escaping.menuItems["JSON Escape"].firstMatch
        XCTAssertTrue(jsonEscape.waitUntilExists(timeout: 3), "no JSON Escape item inside Escape and Unescape")
        app.typeKey(.escape, modifierFlags: [])
    }

    /// The size slider in Settings changes the real cards: its smallest position is the Small size.
    func test_cardSizeSlider_resizesTheShelfCards() {
        launch()
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Appearance")).click()

        let slider = element(AccessibilityID.settingsChoice("cardWidth", "slider"))
        XCTAssertTrue(slider.waitUntilExists(timeout: 5), "no card size slider")
        slider.adjust(toNormalizedSliderPosition: 0)
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        capture("settings-appearance-slider", of: settingsWindow)

        showOverlay()
        let card = cards.firstMatch
        XCTAssertTrue(card.waitUntilExists(timeout: 5))
        XCTAssertEqual(card.frame.width, 160, accuracy: 4, "the slider's smallest position should give Small cards")
    }

    func test_pinnedWindowInCopyOnlyMode_omitsPasteFromCardContextMenu() {
        launch(defaults: ["hasOnboarded": "true", "pinnedWindowAutoPaste": "false"])
        send(.togglePinnedWindow)
        let panel = element(AccessibilityID.pinnedPanel)
        XCTAssertTrue(panel.waitUntilExists(timeout: 10))
        let target = panel.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == %@ AND label CONTAINS %@", AccessibilityID.card, "Team lunch")
        ).firstMatch
        XCTAssertTrue(target.waitUntilExists(timeout: 5))

        target.rightClick()
        let cardMenu = app.menus.containing(.menuItem, identifier: "Mark as Sensitive").firstMatch
        if !cardMenu.waitUntilExists(timeout: 2) {
            target.rightClick()
        }
        XCTAssertTrue(cardMenu.waitUntilExists(timeout: 5), "the card's context menu did not open")
        XCTAssertFalse(
            cardMenu.menuItems.matching(
                NSPredicate(format: "title == 'Paste' OR title BEGINSWITH 'Paste, '")
            ).firstMatch.exists,
            "a copy-only floating window must not offer Paste"
        )
        XCTAssertTrue(cardMenu.menuItems["Copy"].exists)
    }

    func test_contextMenuPasteWithMultipleSelected_pastesOnlyTheClickedCard() {
        launch()
        showOverlay()
        let first = cards.element(boundBy: 0)
        XCTAssertTrue(first.waitUntilExists(timeout: 5))
        overlay.typeKey(.space, modifierFlags: [])
        overlay.typeKey(.rightArrow, modifierFlags: [])
        overlay.typeKey(.space, modifierFlags: [])

        let third = card(containing: "hello@example.com")
        XCTAssertTrue(third.exists)
        third.rightClick()
        let cardMenu = app.menus.containing(.menuItem, identifier: "Mark as Sensitive").firstMatch
        XCTAssertTrue(cardMenu.waitUntilExists(timeout: 5))
        cardMenu.menuItems.matching(
            NSPredicate(format: "title == 'Paste' OR title BEGINSWITH 'Paste, '")
        ).firstMatch.click()

        XCTAssertEqual(
            waitForPaste(count: 1),
            ["hello@example.com"],
            "the context menu's Paste must paste only the card under the pointer, not the multi-selection"
        )
    }
}
