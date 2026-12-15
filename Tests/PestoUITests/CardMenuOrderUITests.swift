// SPDX-License-Identifier: MIT
import XCTest

/// One menu order on every card (Delete last and alone), New Collection… in Move to Collection, and the Mark action on
/// a selection of several cards, each one Undo step.
final class CardMenuOrderUITests: PestoUITestCase {
    private let firstClip = "Remember to renew the domain"

    private func openShelf() {
        launch(seed: "basic", defaults: ["hasOnboarded": "true"])
        showOverlay()
    }

    private func pick(_ cardIndexes: [Int]) {
        var position = 0
        for index in cardIndexes {
            while position < index {
                overlay.typeKey(.rightArrow, modifierFlags: [])
                position += 1
            }
            overlay.typeKey(.space, modifierFlags: [])
        }
    }

    func test_whenRightClickingACard_thenDeleteIsTheLastItemOfTheMenu() {
        openShelf()
        let target = card(containing: firstClip)
        XCTAssertTrue(target.waitUntilExists(timeout: 30))
        target.rightClick()
        let menu = overlay.menus.firstMatch
        XCTAssertTrue(menu.waitUntilExists(timeout: 5))
        let titles = menu.children(matching: .menuItem).allElementsBoundByIndex.map(\.title).filter { !$0.isEmpty }
        XCTAssertEqual(titles.last, "Delete", "Delete closes the menu: \(titles)")
        XCTAssertEqual(titles.count(where: { $0 == "Delete" }), 1)
        capture("card-menu-order")
        app.typeKey(.escape, modifierFlags: [])
    }

    func test_whenChoosingNewCollectionInMoveToCollection_thenTheCollectionIsCreatedWithTheClip() {
        openShelf()
        let target = card(containing: firstClip)
        XCTAssertTrue(target.waitUntilExists(timeout: 30))
        target.rightClick()
        chooseMenuItem("Move to Collection", "New Collection\u{2026}")
        let field = element(AccessibilityID.collectionNameField)
        XCTAssertTrue(field.waitUntilExists(timeout: 5), "the inline creator opens")
        field.click()
        field.typeText("Renewals\r")
        let chip = element(AccessibilityID.collectionChip("Renewals"))
        XCTAssertTrue(chip.waitUntilExists(timeout: 10), "the new collection has a chip")
        chip.click()
        XCTAssertTrue(card(containing: firstClip).waitUntilExists(timeout: 5), "the clip is in the new collection")
        XCTAssertEqual(cardCount(containing: "Pesto keeps your clipboard history"), 0, "only that clip moved")
        capture("new-collection-from-menu")
    }

    func test_whenSeveralCardsAreSelected_thenMarkAppliesToAllOfThem() {
        openShelf()
        XCTAssertTrue(card(containing: firstClip).waitUntilExists(timeout: 30))
        pick([0, 1])
        let marked = NSPredicate(format: "value CONTAINS[c] 'red'")
        let beforeMarked = cards.matching(marked).count
        let mark = element(AccessibilityID.markSelectedMenu)
        XCTAssertTrue(mark.waitUntilExists(timeout: 5), "the selection bar offers Mark")
        mark.click()
        let red = app.menuItems["Red"].firstMatch
        XCTAssertTrue(red.waitUntilExists(timeout: 5))
        red.click()
        XCTAssertTrue(
            waitForCondition(timeout: 5) { self.cards.matching(marked).count >= beforeMarked + 2 },
            "both selected clips carry the mark"
        )
        capture("selection-mark")
        overlay.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(
            waitForCondition(timeout: 5) { self.cards.matching(marked).count == beforeMarked },
            "⌘Z should undo bulk mark in one step"
        )
    }

    func test_whenSeveralTextsAreSelected_thenPrivacyTreatsThemAllAsSecret() {
        openShelf()
        let newest = "Quarterly report draft"
        let second = "Team lunch"
        XCTAssertTrue(card(containing: newest).waitUntilExists(timeout: 30))
        let before = cards.count
        pick([0, 1])
        let privacy = element(AccessibilityID.privacySelectedMenu)
        XCTAssertTrue(privacy.waitUntilExists(timeout: 5), "the selection bar offers Privacy (December 3, note 3)")
        privacy.click()
        let secret = app.menuItems["Treat as Secret"].firstMatch
        XCTAssertTrue(secret.waitUntilExists(timeout: 5))
        secret.click()
        XCTAssertTrue(card(containing: newest).waitForNonExistence(timeout: 5), "the first selected text is hidden")
        XCTAssertTrue(card(containing: second).waitForNonExistence(timeout: 5), "the second selected text is hidden")
        XCTAssertEqual(cards.count, before, "hidden, not removed")
        capture("selection-treat-as-secret")
        overlay.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(card(containing: newest).waitUntilExists(timeout: 5), "⌘Z should undo bulk Treat as Secret")
        XCTAssertTrue(card(containing: second).waitUntilExists(timeout: 5), "⌘Z should restore second secret")
    }
}
