// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// The iPhone passes for the Mac features pass 3 brought over: Decode JWT, an AI action, Ask Pesto and a smart
/// collection. The model is a fixture here (`PESTO_UITEST_AI_FIXTURE`): a real one is a hand check.
@MainActor
final class Pass3UITests: MobileUITestCase {
    func test_whenAHiddenTokenIsDecoded_thenItsPayloadShowsAndCopyPayloadClosesTheSheet() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pass")
        let app = launch(environment: [
            "PESTO_UITEST_JWT": "1", "PESTO_UITEST_DEFAULT_uitestAuthenticationGranted": "true"
        ])
        let token = card(containing: "108 characters hidden", in: app)
        XCTAssertTrue(token.waitForExistence(timeout: timeout))
        XCTAssertFalse(app.staticTexts["Ada Lovelace"].exists, "the token is hidden until it is decoded")

        chooseContextMenuItem("Decode JWT", on: token, in: app)

        XCTAssertTrue(element(MobileAccessibilityID.decodeJWTSheet, in: app).waitForExistence(timeout: timeout))
        XCTAssertTrue(app.staticTexts["Not verified: Pesto never checks the signature."].exists)
        XCTAssertTrue(
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Ada Lovelace")).firstMatch
                .exists,
            "the payload is readable"
        )
        capture("iphone-decode-jwt")

        element(MobileAccessibilityID.decodeJWTCopyPayload, in: app).tap()
        XCTAssertTrue(element(MobileAccessibilityID.decodeJWTSheet, in: app).waitForNonExistence(timeout: timeout))
        XCTAssertFalse(app.staticTexts["Ada Lovelace"].exists, "the card stays hidden")
    }

    func test_whenAHiddenTokenIsDecodedWithoutAuthentication_thenNothingOpens() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pass")
        let app = launch(environment: [
            "PESTO_UITEST_JWT": "1", "PESTO_UITEST_DEFAULT_uitestAuthenticationGranted": "false"
        ])
        let token = card(containing: "108 characters hidden", in: app)
        XCTAssertTrue(token.waitForExistence(timeout: timeout))
        chooseContextMenuItem("Decode JWT", on: token, in: app)
        waitForNonExistence(element(MobileAccessibilityID.decodeJWTSheet, in: app), timeout: 3)
    }

    func test_whenAnAIActionRuns_thenItsAnswerIsInASheetWithCopy() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pass")
        let app = launch(environment: ["PESTO_UITEST_AI_FIXTURE": "1"])
        let note = card(containing: "Packing list", in: app)
        XCTAssertTrue(note.waitForExistence(timeout: timeout))
        chooseContextMenuItem("AI Actions", "Summarize", on: note, in: app)

        let answer = element(MobileAccessibilityID.aiAnswer, in: app)
        XCTAssertTrue(answer.waitForExistence(timeout: timeout))
        XCTAssertTrue((answer.label).contains("Summary:"), "the fixture model answered: \(answer.label)")
        capture("iphone-ai-result")
        XCTAssertTrue(element(MobileAccessibilityID.aiCopy, in: app).isEnabled)
        element(MobileAccessibilityID.aiDone, in: app).tap()
        XCTAssertTrue(element(MobileAccessibilityID.aiSheet, in: app).waitForNonExistence(timeout: timeout))
    }

    func test_whenTheModelIsOff_thenAIActionsAreGreyedOutWithTheReason() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pass")
        let app = launch(environment: [
            "PESTO_UITEST_AI_FIXTURE": "1", "PESTO_UITEST_DEFAULT_appleIntelligenceEnabled": "false"
        ])
        let note = card(containing: "Packing list", in: app)
        XCTAssertTrue(note.waitForExistence(timeout: timeout))
        chooseContextMenuItem("AI Actions", on: note, in: app)
        let summarize = app.buttons["Summarize"]
        XCTAssertTrue(summarize.waitForExistence(timeout: timeout))
        XCTAssertFalse(summarize.isEnabled)
        XCTAssertTrue(
            app.staticTexts["Turned off in Pesto\u{2019}s settings."].exists
                || app.buttons["Turned off in Pesto\u{2019}s settings."].exists,
            "the reason is said"
        )
    }

    func test_whenAskIsChosen_thenTheSentenceBecomesFilters() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pass")
        let app = launch()
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForExistence(timeout: timeout))
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        field.typeText("links today")
        let ask = element(MobileAccessibilityID.askChip, in: app)
        XCTAssertTrue(ask.waitForExistence(timeout: timeout), "words in the field offer Ask")
        ask.tap()

        let asked = element(MobileAccessibilityID.askedChip, in: app)
        XCTAssertTrue(asked.waitForExistence(timeout: timeout), "what Ask found is one chip")
        XCTAssertTrue(asked.label.contains("Links"), "\(asked.label)")
        XCTAssertTrue(card(containing: "copypesto.net", in: app).waitForExistence(timeout: timeout))
        XCTAssertFalse(card(containing: "Packing list", in: app).exists, "only links remain")
        capture("iphone-ask")

        asked.tap()
        waitForNonExistence(asked, timeout: 3, "choosing the chip takes the filters off")
    }

    func test_whenASmartCollectionIsMade_thenItFillsItselfFromItsRule() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pass")
        let app = launch()
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForExistence(timeout: timeout))
        let newCollection = app.buttons["New Collection"].firstMatch
        XCTAssertTrue(newCollection.waitForExistence(timeout: timeout))
        newCollection.tap()
        let name = element(MobileAccessibilityID.collectionNameField, in: app)
        if !name.waitForExistence(timeout: 3) { newCollection.tap() }
        XCTAssertTrue(name.waitForExistence(timeout: timeout))
        name.typeText("Web")
        app.buttons["Smart"].firstMatch.tap()
        let value = element(MobileAccessibilityID.smartRuleValue, in: app)
        XCTAssertTrue(value.waitForExistence(timeout: timeout), "a smart collection asks for a rule")
        capture("iphone-smart-collection-editor")
        value.tap()
        app.buttons["Link"].firstMatch.tap()
        element(MobileAccessibilityID.saveCollectionButton, in: app).tap()

        let chip = element(MobileAccessibilityID.chipRow, in: app).buttons["Web"]
        XCTAssertTrue(chip.waitForExistence(timeout: timeout))
        XCTAssertTrue(card(containing: "copypesto.net", in: app).waitForExistence(timeout: timeout))
        XCTAssertFalse(card(containing: "Packing list", in: app).exists, "the rule leaves the notes out")
    }

    func test_whenARuleIsRemoved_thenTheOtherRuleKeepsItsValue() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pass")
        let app = launch()
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForExistence(timeout: timeout))
        app.buttons["New Collection"].firstMatch.tap()
        XCTAssertTrue(element(MobileAccessibilityID.collectionNameField, in: app).waitForExistence(timeout: timeout))
        app.buttons["Smart"].firstMatch.tap()
        let values = app.descendants(matching: .any).matching(identifier: MobileAccessibilityID.smartRuleValue)
        XCTAssertTrue(values.firstMatch.waitForExistence(timeout: timeout))
        values.firstMatch.tap()
        app.buttons["Link"].firstMatch.tap()
        element(MobileAccessibilityID.smartAddRule, in: app).tap()
        let removeRule = app.buttons["Remove Rule"].firstMatch
        XCTAssertTrue(removeRule.waitForExistence(timeout: timeout), "adding a rule enables Remove Rule")

        removeRule.tap()

        XCTAssertTrue(app.buttons["Remove Rule"].waitForNonExistence(timeout: timeout), "a group keeps its last rule")
        let settled = NSPredicate(format: "count == 1")
        let countExpectation = XCTNSPredicateExpectation(predicate: settled, object: values)
        XCTAssertEqual(XCTWaiter.wait(for: [countExpectation], timeout: timeout), .completed, "one rule is left")
        let left = values.firstMatch
        let keptSecondRule = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Text", "Text")
        let labelExpectation = XCTNSPredicateExpectation(predicate: keptSecondRule, object: left)
        XCTAssertEqual(
            XCTWaiter.wait(for: [labelExpectation], timeout: timeout),
            .completed,
            "the first rule, Link, went and the second, Text, stayed: \(left.label)"
        )
    }

    func test_onIPad_anAIActionFromTheInlineDetailShowsOneSheetWithItsAnswer() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "the iPad pass")
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = launch(environment: ["PESTO_UITEST_AI_FIXTURE": "1"])
        let note = card(containing: "Packing list", in: app)
        XCTAssertTrue(note.waitForExistence(timeout: timeout))
        openDetail(of: note, in: app)

        app.buttons["More"].firstMatch.tap()
        let menu = app.buttons["AI Actions"]
        XCTAssertTrue(menu.waitForExistence(timeout: timeout))
        menu.tap()
        let summarize = app.buttons["Summarize"]
        XCTAssertTrue(summarize.waitForExistence(timeout: timeout))
        summarize.tap()

        let answer = element(MobileAccessibilityID.aiAnswer, in: app)
        XCTAssertTrue(answer.waitForExistence(timeout: timeout), "the answer opens")
        XCTAssertTrue(answer.label.contains("Summary:"), answer.label)
        XCTAssertEqual(
            app.descendants(matching: .any).matching(identifier: MobileAccessibilityID.aiSheet).count, 1,
            "one sheet, not one from the library and one from the inspector"
        )
        element(MobileAccessibilityID.aiDone, in: app).tap()
        XCTAssertTrue(element(MobileAccessibilityID.aiSheet, in: app).waitForNonExistence(timeout: timeout))
    }

    func test_onIPhone_leadingEdgePullOpensSettingsAndAccentUpdatesSheet() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pass")
        let app = launch(environment: ["PESTO_UITEST_DEFAULT_appearanceMode": "dark"])
        waitForSeededClips(in: app)

        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5))
        start.press(forDuration: 0.02, thenDragTo: end)

        let picker = element(MobileAccessibilityID.accentPicker, in: app)
        XCTAssertTrue(picker.waitForExistence(timeout: timeout), "leading-edge swipe opens Settings")

        let brand = element(MobileAccessibilityID.accentChoice("brand"), in: app)
        let graphite = element(MobileAccessibilityID.accentChoice("graphite"), in: app)
        let custom = element(MobileAccessibilityID.accentChoice("custom"), in: app)
        XCTAssertTrue(brand.exists && graphite.exists && custom.exists)
        XCTAssertLessThan(abs(graphite.frame.midY - brand.frame.midY), 10, "swatches stay on one row")
        XCTAssertLessThan(abs(custom.frame.midY - brand.frame.midY), 10, "custom color picker stays on the same row")
        XCTAssertTrue(
            app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Basil")).firstMatch.exists
                || app.staticTexts["Basil"].exists,
            "dark mode displays Basil when darkTheme is unset"
        )

        element(MobileAccessibilityID.accentChoice("purple"), in: app).tap()
        capture("iphone-settings-purple-dark")

        let keyboardButton = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Keyboard & AutoFill"))
            .firstMatch
        var swipes = 0
        while !keyboardButton.isHittable, swipes < 4 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(keyboardButton.waitForExistence(timeout: timeout))
        capture("iphone-settings-purple-bottom")
        keyboardButton.tap()
        XCTAssertTrue(app.navigationBars["Keyboard & AutoFill"].waitForExistence(timeout: timeout))
        capture("iphone-keyboard-settings-purple")

        app.navigationBars["Keyboard & AutoFill"].buttons.firstMatch.tap()
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: timeout))
        done.tap()
        XCTAssertTrue(element(MobileAccessibilityID.clipCard, in: app).waitForExistence(timeout: timeout))
    }
}
