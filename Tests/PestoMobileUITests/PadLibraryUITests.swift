// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// What only the iPad has, on a seeded, isolated launch: the hardware keyboard's commands, a card's menu reaching the
/// sidebar, the inline inspector and smart collections, and the grid in both orientations.
@MainActor
final class PadLibraryUITests: MobileUITestCase {
    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "the iPad pass")
    }

    func test_onIPad_whenACollectionNameIsLong_thenTheSidebarLabelWraps() {
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = launch(environment: ["PESTO_UITEST_LONG_COLLECTION": "1"])
        waitForSeededClips(in: app, atLeast: 1)
        let sidebar = element(MobileAccessibilityID.sidebar, in: app)
        XCTAssertTrue(sidebar.waitForExistence(timeout: timeout))
        let fullName = "Quarterly planning and travel arrangements for the whole team"
        let collection = sidebar.staticTexts[fullName]
        let all = sidebar.staticTexts["All Clips"]
        XCTAssertTrue(collection.waitForExistence(timeout: timeout))
        XCTAssertTrue(all.exists)
        XCTAssertGreaterThan(collection.frame.height, all.frame.height * 1.5)
        capture("ipad-long-collection-name")
    }

    /// XCUITest sends a key only to an element with text focus, and a card never has it, so ⌘F from the grid is a hand
    /// check; from the search field, ⌘N and ⌘S reach the app's commands.
    func test_onIPad_withTheKeyboardCommandNWritesANoteThatCommandSSaves() {
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = launch()
        waitForSeededClips(in: app)
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        app.typeText("keyboard")
        XCTAssertTrue(
            card(containing: "Packing list", in: app).waitForNonExistence(timeout: timeout),
            "the search filters the grid"
        )

        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(app.navigationBars["New Note"].waitForExistence(timeout: timeout), "⌘N opens the composer")
        app.typeText("Written with the keyboard")
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(app.navigationBars["New Note"].waitForNonExistence(timeout: timeout), "⌘S saves and closes")
        XCTAssertTrue(
            card(containing: "Written with the keyboard", in: app).waitForExistence(timeout: timeout),
            "the saved note joins the search it matches"
        )
        capture("ipad-keyboard-note")
    }

    func test_onIPad_whenTabAndTheArrowKeysMoveTheFocus_thenTheGridStaysInPlace() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = launch()
        waitForSeededClips(in: app)
        let leftEdge = { [self] in cards(in: app).allElementsBoundByIndex.map(\.frame.minX).min() }
        let before = try XCTUnwrap(leftEdge())

        for round in 1...5 {
            app.typeKey(.tab, modifierFlags: [])
            for _ in 0..<3 {
                app.typeKey(.rightArrow, modifierFlags: [])
            }
            capture("ipad-grid-after-tab-\(round)")
            let after = try XCTUnwrap(leftEdge())
            XCTAssertEqual(after, before, accuracy: 1, "the grid never moves sideways (Tab \(round))")
        }
    }

    func test_onIPad_aCardsMenuPinsItAndTheSidebarsPinnedShowsIt() {
        let app = launch()
        waitForSeededClips(in: app)
        let sidebar = element(MobileAccessibilityID.sidebar, in: app)
        if !sidebar.exists { app.buttons["Show Sidebar"].firstMatch.tap() }
        XCTAssertTrue(sidebar.waitForExistence(timeout: timeout))

        chooseContextMenuItem("Pin", on: card(containing: "Packing list", in: app), in: app)

        sidebar.staticTexts["Pinned"].tap()
        XCTAssertTrue(
            card(containing: "3F7D4E", in: app).waitForNonExistence(timeout: timeout),
            "Pinned leaves out what is not pinned"
        )
        XCTAssertTrue(visibleCard(containing: "Packing list", in: app), "the newly pinned clip is in Pinned")
        XCTAssertTrue(visibleCard(containing: "Gate B7", in: app), "the seeded pin stays")
        pressForContextMenu(card(containing: "Packing list", in: app), in: app)
        XCTAssertTrue(app.buttons["Unpin"].waitForExistence(timeout: timeout), "the pin was saved")
        capture("ipad-pinned")
    }

    func test_onIPad_theGridFillsBothOrientationsWithMoreThanOneColumn() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            let app = launch()
            waitForSeededClips(in: app)
            let grid = element(MobileAccessibilityID.clipGrid, in: app)
            XCTAssertTrue(grid.waitForExistence(timeout: timeout))
            let window = app.windows.firstMatch.frame
            XCTAssertEqual(window.width > window.height, orientation == .landscapeLeft, "the window turned")
            let first = cards(in: app).firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: timeout) && first.isHittable, "the grid settled")
            XCTAssertLessThan(first.frame.width, grid.frame.width / 2, "more than one column in \(orientation)")
            capture("ipad-grid-\(orientation == .portrait ? "portrait" : "landscape")")
            app.terminate()
        }
    }

    func test_onIPad_editingTextInTheInspectorUpdatesTheGridAndOffersUndo() {
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = launch()
        let target = card(containing: "Packing list", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
        openDetail(of: target, in: app)

        let editor = element(MobileAccessibilityID.textEditor, in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: timeout), "the inspector's text is typed into in place")
        XCTAssertFalse(element(MobileAccessibilityID.editTextButton, in: app).exists)
        _ = waitForSettledFrame(editor)
        editor.tap()
        editor.typeText(" and sunscreen")
        let typed = NSPredicate { _, _ in
            (editor.value as? String)?.contains("sunscreen") == true
        }
        XCTAssertTrue(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: typed, object: nil)], timeout: 5) == .completed,
            "the typed text settled in the editor before switching clips"
        )
        let other = card(containing: "copypesto.net", in: app)
        XCTAssertTrue(other.waitForExistence(timeout: timeout))
        openDetail(of: other, in: app)

        XCTAssertTrue(
            card(containing: "sunscreen", in: app).waitForExistence(timeout: timeout),
            "moving to another clip saved the edit and the grid updates inline"
        )
        capture("ipad-inspector-text-edited")

        let undo = element(MobileAccessibilityID.undoButton, in: app)
        XCTAssertTrue(undo.waitForExistence(timeout: timeout), "Undo is offered after saving")
        undo.tap()
        XCTAssertTrue(card(containing: "sunscreen", in: app).waitForNonExistence(timeout: timeout), "Undo reverts edit")
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForExistence(timeout: timeout))
    }

    func test_onIPad_aSmartCollectionFromTheSidebarJoinsItAndFiltersTheGrid() {
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = launch()
        waitForSeededClips(in: app)
        let sidebar = element(MobileAccessibilityID.sidebar, in: app)
        if !sidebar.exists { app.buttons["Show Sidebar"].firstMatch.tap() }
        XCTAssertTrue(sidebar.waitForExistence(timeout: timeout))

        sidebar.buttons["New Collection"].firstMatch.tap()
        let name = element(MobileAccessibilityID.collectionNameField, in: app)
        XCTAssertTrue(name.waitForExistence(timeout: timeout))
        name.typeText("Web")
        app.buttons["Smart"].firstMatch.tap()
        let value = element(MobileAccessibilityID.smartRuleValue, in: app)
        XCTAssertTrue(value.waitForExistence(timeout: timeout), "a smart collection asks for a rule")
        value.tap()
        app.buttons["Link"].firstMatch.tap()
        element(MobileAccessibilityID.saveCollectionButton, in: app).tap()

        XCTAssertTrue(sidebar.staticTexts["Web"].waitForExistence(timeout: timeout), "smart collection joins sidebar")
        XCTAssertTrue(card(containing: "copypesto.net", in: app).waitForExistence(timeout: timeout))
        XCTAssertFalse(visibleCard(containing: "Packing list", in: app), "the rule leaves the notes out")
        capture("ipad-smart-collection")
    }

    func test_onIPad_decodeJWTFromTheInspectorMoreMenuShowsThePayload() {
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = launch(environment: [
            "PESTO_UITEST_JWT": "1", "PESTO_UITEST_DEFAULT_uitestAuthenticationGranted": "true"
        ])
        let token = card(containing: "108 characters hidden", in: app)
        XCTAssertTrue(token.waitForExistence(timeout: timeout))
        openDetail(of: token, in: app)

        app.buttons["More"].firstMatch.tap()
        let decode = app.buttons["Decode JWT"]
        XCTAssertTrue(decode.waitForExistence(timeout: timeout))
        decode.tap()

        XCTAssertTrue(element(MobileAccessibilityID.decodeJWTSheet, in: app).waitForExistence(timeout: timeout))
        XCTAssertTrue(
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Ada Lovelace")).firstMatch.exists,
            "the payload is readable"
        )
        capture("ipad-decode-jwt")

        element(MobileAccessibilityID.decodeJWTCopyPayload, in: app).tap()
        XCTAssertTrue(element(MobileAccessibilityID.decodeJWTSheet, in: app).waitForNonExistence(timeout: timeout))
        XCTAssertFalse(app.staticTexts["Ada Lovelace"].exists, "the card stays hidden")
    }
}
