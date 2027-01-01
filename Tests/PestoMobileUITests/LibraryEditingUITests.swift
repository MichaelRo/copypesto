// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// The iPhone passes for what the polish round added: editing a clip's text, the appearance handed back to the
/// system after Dark, a collection's icon and the offer to add what was copied.
@MainActor
final class LibraryEditingUITests: MobileUITestCase {
    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pass")
    }

    /// The relative luminance (0 black, 1 white) of one point of a screenshot, in points.
    private func luminance(of screenshot: XCUIScreenshot, at point: CGPoint) -> CGFloat {
        guard let image = screenshot.image.cgImage else { return -1 }
        let scale = screenshot.image.scale
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn = pixel.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            let height = CGFloat(image.height)
            context.draw(image, in: CGRect(
                x: -point.x * scale, y: -(height - point.y * scale - 1),
                width: CGFloat(image.width), height: height
            ))
            return true
        }
        guard drawn else { return -1 }
        return (0.2126 * CGFloat(pixel[0]) + 0.7152 * CGFloat(pixel[1]) + 0.0722 * CGFloat(pixel[2])) / 255
    }

    func test_whenTextEditedAndDoneTapped_thenTheEditIsSavedAndUndoIsOffered() {
        let app = launch()
        let target = card(containing: "Packing list", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
        openDetail(of: target, in: app)

        let editor = element(MobileAccessibilityID.textEditor, in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: timeout), "a text clip is typed into where it is shown")
        XCTAssertFalse(element(MobileAccessibilityID.editTextButton, in: app).exists, "no Edit Text mode to enter")
        let title = element(MobileAccessibilityID.clipTitleField, in: app)
        XCTAssertTrue(title.exists)
        XCTAssertLessThan(title.frame.midY, editor.frame.minY, "the title names the clip above its text")
        capture("iphone-detail-edit-text")
        editor.tap()
        editor.typeText(" and sunscreen")
        capture("iphone-text-editing")
        XCTAssertFalse(app.buttons["Save"].exists, "the editor saves by itself; there is no second button to find")

        title.tap()
        XCTAssertTrue(editor.exists, "moving to the title keeps the text editable in place")
        XCTAssertTrue((editor.value as? String ?? "").contains("sunscreen"), "the typed text stays on the card")
        XCTAssertFalse(element(MobileAccessibilityID.editTextButton, in: app).exists)

        element(MobileAccessibilityID.clipDetailDone, in: app).tap()

        XCTAssertTrue(card(containing: "sunscreen", in: app).waitForExistence(timeout: timeout), "the edit was kept")
        let undo = element(MobileAccessibilityID.undoButton, in: app)
        XCTAssertTrue(undo.waitForExistence(timeout: timeout), "Undo is the way back")
        capture("iphone-text-edited")
        undo.tap()
        XCTAssertTrue(card(containing: "sunscreen", in: app).waitForNonExistence(timeout: timeout))
    }

    func test_whenMakeSnippetIsTapped_thenTheCardBecomesASnippetWithItsQuestionsBelow() {
        let app = launch()
        let target = card(containing: "Packing list", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
        openDetail(of: target, in: app)
        XCTAssertTrue(element(MobileAccessibilityID.textEditor, in: app).waitForExistence(timeout: timeout))
        let questions = element(MobileAccessibilityID.snippetQuestions, in: app)
        XCTAssertFalse(questions.exists, "a plain clip has no When you copy section")

        let make = element(MobileAccessibilityID.makeSnippetButton, in: app)
        XCTAssertTrue(make.waitForExistence(timeout: timeout), "Make Snippet sits under a text clip's card")
        make.tap()

        XCTAssertTrue(questions.waitForExistence(timeout: timeout), "the question shows under the card")
        XCTAssertTrue(element(MobileAccessibilityID.snippetInsertMenu, in: app).exists, "Insert replaces Make Snippet")
        XCTAssertFalse(make.exists)
        XCTAssertFalse(element(MobileAccessibilityID.snippetEditor, in: app).exists, "no editor sheet opens")
        capture("iphone-snippet-in-card")
        element(MobileAccessibilityID.clipDetailDone, in: app).tap()
        let undo = element(MobileAccessibilityID.undoButton, in: app)
        XCTAssertTrue(undo.waitForExistence(timeout: timeout), "one Undo takes the snippet back")
        undo.tap()
        XCTAssertTrue(card(containing: "{{input:", in: app).waitForNonExistence(timeout: timeout))
        openDetail(of: card(containing: "Packing list", in: app), in: app)
        XCTAssertFalse(questions.exists)
        XCTAssertTrue(make.waitForExistence(timeout: timeout))
    }

    func test_whenATagIsAddedInTheDetail_thenItShowsAsAChip() {
        let app = launch()
        let target = card(containing: "Packing list", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
        openDetail(of: target, in: app)

        let add = element(MobileAccessibilityID.addTagButton, in: app)
        XCTAssertTrue(add.waitForExistence(timeout: timeout))
        add.tap()
        let field = element(MobileAccessibilityID.newTagField, in: app)
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.typeText("#genoa\n")

        XCTAssertTrue(app.buttons["Tag genoa"].firstMatch.waitForExistence(timeout: timeout), "the tag is a chip")
        XCTAssertTrue(add.waitForExistence(timeout: timeout), "+ Tag is offered again")
        capture("iphone-detail-tag-added")
    }

    func test_whenPestoLeavesTheScreenWithATagHalfTyped_thenTheTagIsStillBeingTyped() {
        let app = launch()
        let target = card(containing: "Packing list", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
        openDetail(of: target, in: app)
        let add = element(MobileAccessibilityID.addTagButton, in: app)
        XCTAssertTrue(add.waitForExistence(timeout: timeout))
        add.tap()
        let field = element(MobileAccessibilityID.newTagField, in: app)
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.typeText("gen")

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: timeout))
        app.activate()

        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        XCTAssertEqual(field.value as? String, "gen")
        XCTAssertFalse(app.buttons["Tag gen"].exists, "a half-typed word is not a tag")
    }

    func test_whenDarkIsSetBackToSystem_thenTheControlsAreLightAgain() {
        let app = launch(environment: ["PESTO_UITEST_DEFAULT_appearanceMode": "dark"])
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForExistence(timeout: timeout))
        let window = app.windows.firstMatch.frame
        let ground = CGPoint(x: 4, y: window.midY)
        XCTAssertLessThan(luminance(of: XCUIScreen.main.screenshot(), at: ground), 0.3, "the launch is dark")

        element(MobileAccessibilityID.settingsButton, in: app).tap()
        let system = app.buttons["settings-appearance-system"].firstMatch
        XCTAssertTrue(system.waitForExistence(timeout: timeout))
        system.tap()
        _ = waitForCondition(timeout: 3) {
            self.luminance(of: XCUIScreen.main.screenshot(), at: CGPoint(x: 4, y: window.maxY - 40)) > 0.7
        }
        let sheet = XCUIScreen.main.screenshot()
        capture("iphone-settings-after-system", sheet)
        XCTAssertGreaterThan(luminance(of: sheet, at: CGPoint(x: 4, y: window.maxY - 40)), 0.7, "the sheet is light")

        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForExistence(timeout: timeout))
        let library = XCUIScreen.main.screenshot()
        capture("iphone-library-after-system", library)
        XCTAssertGreaterThan(luminance(of: library, at: ground), 0.7, "the ground is light")
        let search = app.searchFields.firstMatch
        if search.exists {
            let field = search.frame
            XCTAssertGreaterThan(
                luminance(of: library, at: CGPoint(x: field.minX + 8, y: field.midY)), 0.6, "the search bar is light"
            )
        }
    }

    func test_whenACollectionIsCreated_thenItsIconIsChosenAndShownOnTheChip() {
        let app = launch()
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForExistence(timeout: timeout))
        app.buttons["New Collection"].firstMatch.tap()
        let name = element(MobileAccessibilityID.collectionNameField, in: app)
        XCTAssertTrue(name.waitForExistence(timeout: timeout))
        name.typeText("Recipes")
        let leaf = app.buttons["Leaf"].firstMatch
        XCTAssertTrue(leaf.waitForExistence(timeout: timeout), "Core's icons are offered")
        leaf.tap()
        app.buttons["Orange"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Leaf"].firstMatch.isSelected, "the chosen icon reads as chosen")
        capture("iphone-collection-icon-picker")
        element(MobileAccessibilityID.saveCollectionButton, in: app).tap()

        let chip = element(MobileAccessibilityID.chipRow, in: app).buttons["Recipes"]
        XCTAssertTrue(chip.waitForExistence(timeout: timeout))
        capture("iphone-collection-chip", element(MobileAccessibilityID.chipRow, in: app).screenshot())
    }

    func test_whenSomethingWasCopiedElsewhere_thenItIsOfferedWithThePasteButton() {
        let app = launch(environment: ["PESTO_UITEST_CLIPBOARD": "Copied in another app"])
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForExistence(timeout: timeout))
        let banner = element(MobileAccessibilityID.clipboardOffer, in: app)
        XCTAssertTrue(banner.waitForExistence(timeout: timeout), "the copy is offered")
        XCTAssertTrue(banner.staticTexts["Add what you copied"].exists)
        XCTAssertTrue(element(MobileAccessibilityID.toolbarPasteButton, in: app).exists)
        capture("iphone-clipboard-offer")
        banner.buttons["Not Now"].tap()
        waitForNonExistence(banner, timeout: 5, "Not Now takes the offer down")
    }

    func test_whenClipboardIsEmpty_thenTheToolbarHasNoPasteAction() {
        let app = launch()
        waitForSeededClips(in: app)
        XCTAssertFalse(element(MobileAccessibilityID.toolbarPasteButton, in: app).exists)
    }

    func test_chipRowStaysFixedVertically_andSelectionModeAllowsScrollAndHorizontalSwipe() {
        let app = launch()
        waitForSeededClips(in: app)

        let chips = element(MobileAccessibilityID.chipRow, in: app)
        XCTAssertTrue(chips.exists)
        let chipsMinYBefore = chips.frame.minY
        let firstCardBefore = cards(in: app).element(boundBy: 0).frame.minY

        let chipStart = chips.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let chipDown = chips.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 4.0))
        chipStart.press(forDuration: 0.05, thenDragTo: chipDown)
        XCTAssertEqual(chips.frame.minY, chipsMinYBefore, accuracy: 2.0, "chip row must not drag vertically")
        XCTAssertEqual(
            cards(in: app).element(boundBy: 0).frame.minY,
            firstCardBefore,
            accuracy: 2.0,
            "dragging chip row down must not trigger grid pull-to-refresh"
        )

        element(MobileAccessibilityID.selectClipsButton, in: app).tap()
        XCTAssertTrue(
            app.staticTexts["0 clips selected"].waitForExistence(timeout: timeout),
            "selection bar opens"
        )

        let card0 = cards(in: app).element(boundBy: 0)
        let card1 = cards(in: app).element(boundBy: 1)
        let start = card0.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let end = card1.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(
            app.staticTexts["2 clips selected"].waitForExistence(timeout: timeout),
            "horizontal swipe selects across cards in selection mode"
        )

        let grid = element(MobileAccessibilityID.clipGrid, in: app)
        let cardLabelBeforeScroll = card0.label
        let cardYBeforeScroll = card0.frame.minY
        grid.swipeUp()
        let topCardAfter = cards(in: app).element(boundBy: 0)
        let scrolledOffAndRecycled = topCardAfter.label != cardLabelBeforeScroll
        let movedUpInViewport = topCardAfter.frame.minY < cardYBeforeScroll - 20
        XCTAssertTrue(
            scrolledOffAndRecycled || movedUpInViewport,
            "vertical scroll still moves cards in selection mode"
        )
    }

    func test_whenQuestionFindsNoDirectMatches_thenAskChipAndEmptyStateCTAAreShown() {
        let app = launch()
        waitForSeededClips(in: app)

        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        field.typeText("links from yesterday")

        XCTAssertTrue(
            element(MobileAccessibilityID.askChip, in: app).waitForExistence(timeout: timeout),
            "Ask chip is immediately visible while searching"
        )
        let askCTA = element(MobileAccessibilityID.emptyStateAskButton, in: app)
        XCTAssertTrue(
            askCTA.waitForExistence(timeout: timeout),
            "No-results empty state offers an Ask Pesto CTA for natural-language queries"
        )
        askCTA.tap()
        XCTAssertTrue(
            element(MobileAccessibilityID.askedChip, in: app).waitForExistence(timeout: timeout),
            "Tapping the empty-state Ask Pesto CTA applies Ask filters"
        )
    }

    func test_whenPlusIsHeld_thenNewSnippetAndNewNoteAreOfferedInBothScopes() {
        let app = launch()
        waitForSeededClips(in: app)

        let plus = element(MobileAccessibilityID.newNoteButton, in: app)
        XCTAssertTrue(plus.waitForExistence(timeout: timeout))
        plus.press(forDuration: 0.8)
        let newSnippet = app.buttons["New Snippet"].firstMatch
        XCTAssertTrue(newSnippet.waitForExistence(timeout: timeout), "holding + in All offers New Snippet")
        newSnippet.tap()
        XCTAssertTrue(element(MobileAccessibilityID.snippetEditor, in: app).waitForExistence(timeout: timeout))
        let body = element(MobileAccessibilityID.snippetBodyEditor, in: app)
        XCTAssertTrue(body.waitForExistence(timeout: timeout))
        body.tap()
        body.typeText("Hi {{input:Name}}")
        element(MobileAccessibilityID.snippetSaveButton, in: app).tap()
        XCTAssertTrue(element(MobileAccessibilityID.snippetEditor, in: app).waitForNonExistence(timeout: timeout))

        let chipRow = element(MobileAccessibilityID.chipRow, in: app)
        let snippetsChip = chipRow.buttons["Snippets"].firstMatch
        if !snippetsChip.exists { chipRow.swipeLeft() }
        XCTAssertTrue(snippetsChip.waitForExistence(timeout: timeout))
        snippetsChip.tap()
        plus.press(forDuration: 0.8)
        let newNote = app.buttons["New Note"].firstMatch
        XCTAssertTrue(newNote.waitForExistence(timeout: timeout), "holding + in Snippets offers New Note")
        newNote.tap()
        XCTAssertTrue(app.navigationBars["New Note"].waitForExistence(timeout: timeout))
    }

    /// The card's layouts keep what does not fit far outside the card, and VoiceOver would aim there.
    func test_whenLibraryShowsACard_thenItsFrameFitsTheScreen() {
        let app = launch()
        waitForSeededClips(in: app)
        for card in cards(in: app).allElementsBoundByIndex {
            XCTAssertLessThan(card.frame.width, app.frame.width, card.label)
            XCTAssertLessThan(card.frame.height, app.frame.height, card.label)
        }
    }

    func test_whenPasteButtonAppears_thenLeadingWordmarkDoesNotShift() {
        let withoutPaste = launch()
        waitForSeededClips(in: withoutPaste)
        let titleWithoutPaste = element(MobileAccessibilityID.libraryTitle, in: withoutPaste)
        XCTAssertTrue(titleWithoutPaste.waitForExistence(timeout: timeout))
        let minXWithoutPaste = titleWithoutPaste.frame.minX
        withoutPaste.terminate()

        let withPaste = launch(environment: ["PESTO_UITEST_CLIPBOARD": "Copied elsewhere"])
        waitForSeededClips(in: withPaste)
        XCTAssertTrue(
            element(MobileAccessibilityID.toolbarPasteButton, in: withPaste).waitForExistence(timeout: timeout)
        )
        let titleWithPaste = element(MobileAccessibilityID.libraryTitle, in: withPaste)
        XCTAssertTrue(titleWithPaste.waitForExistence(timeout: timeout))
        XCTAssertEqual(
            titleWithPaste.frame.minX,
            minXWithoutPaste,
            accuracy: 1.0,
            "the leading wordmark stays fixed whether Paste is shown or not"
        )
        XCTAssertGreaterThanOrEqual(
            titleWithPaste.frame.width,
            70,
            "the leading wordmark keeps its full size even when Paste is shown"
        )
    }

    private struct TitleMeasure {
        let wordmark: CGFloat
        let collection: CGFloat
        let controlsMinX: CGFloat
        let titleMaxX: CGFloat
        let width: CGFloat
    }

    private func collectionTitleMinX(
        environment: [String: String] = [:], arguments: [String] = [], longName: Bool = true
    )
    -> TitleMeasure {
        var env = environment
        if longName { env["PESTO_UITEST_LONG_COLLECTION"] = "1" }
        let prefix = longName ? "Quarterly" : "Trip"
        let app = launch(environment: env, arguments: arguments)
        let isAccessibilitySize = arguments.contains { $0.contains("Accessibility") }
        waitForSeededClips(in: app, atLeast: isAccessibilitySize ? 2 : 4)
        let title = element(MobileAccessibilityID.libraryTitle, in: app)
        XCTAssertTrue(title.waitForExistence(timeout: timeout))
        let wordmark = title.frame.minX
        let chipRow = element(MobileAccessibilityID.chipRow, in: app)
        let chip = chipRow.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        if !chip.exists { chipRow.swipeLeft() }
        XCTAssertTrue(chip.waitForExistence(timeout: timeout))
        chip.tap()
        let named = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        XCTAssertTrue(named.waitForExistence(timeout: timeout))
        capture("collection-title")
        XCTAssertTrue(
            element(MobileAccessibilityID.selectClipsButton, in: app).exists,
            "the controls stay in the bar, not in its overflow menu"
        )
        let controls = app.navigationBars.firstMatch.buttons.allElementsBoundByIndex
            .filter { $0.frame.minX > title.frame.minX + 40 }.map(\.frame.minX)
        return TitleMeasure(
            wordmark: wordmark, collection: title.frame.minX, controlsMinX: controls.min() ?? .infinity,
            titleMaxX: title.frame.maxX, width: title.frame.width
        )
    }

    func test_whenACollectionWithALongNameIsOpen_thenItsTitleStartsWhereTheWordmarkStarts() {
        let measured = collectionTitleMinX()
        XCTAssertEqual(measured.collection, measured.wordmark, accuracy: 1.0, "the name starts at the wordmark's edge")
        XCTAssertLessThanOrEqual(measured.titleMaxX, measured.controlsMinX + 1, "the name stops before the controls")
        XCTAssertGreaterThan(
            measured.width, (measured.controlsMinX - measured.collection) * 0.6,
            "a long name uses the room up to the controls, not a sliver of it (December 3: \"U...\")"
        )
    }

    func test_whenAShortCollectionNameIsOpen_thenItsTitleStartsWhereTheWordmarkStarts() {
        let measured = collectionTitleMinX(longName: false)
        XCTAssertEqual(measured.collection, measured.wordmark, accuracy: 1.0, "the name starts at the wordmark's edge")
        XCTAssertGreaterThan(measured.width, 33, "\"Trip\" is 37 points wide; cut, it was 29")
    }

    func test_whenACollectionIsOpenWithPasteShown_thenItsTitleStillStartsAtTheWordmarksEdge() {
        let measured = collectionTitleMinX(environment: ["PESTO_UITEST_CLIPBOARD": "Copied elsewhere"])
        XCTAssertEqual(measured.collection, measured.wordmark, accuracy: 1.0)
        XCTAssertLessThanOrEqual(measured.titleMaxX, measured.controlsMinX + 1)
    }

    func test_whenACollectionIsOpenAtAX3_thenItsTitleStillStartsAtTheWordmarksEdge() {
        let measured = collectionTitleMinX(
            arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        )
        XCTAssertEqual(measured.collection, measured.wordmark, accuracy: 1.0)
    }

    func test_whenALinkHasATitleAndAPageTitle_thenItsCardSaysBoth() {
        let app = launch(environment: ["PESTO_UITEST_TITLES": "1"])
        waitForSeededClips(in: app)
        let link = card(containing: "Guide notes", in: app)
        XCTAssertTrue(link.waitForExistence(timeout: timeout), "the person's title is on the card")
        XCTAssertTrue(link.label.contains("Pesto User Guide"), "and so is the page title: \(link.label)")
    }

    func test_whenAHiddenSecretHasATitle_thenItsCardSaysTheTitleAndNotTheValue() {
        let app = launch(environment: ["PESTO_UITEST_TITLES": "1"])
        waitForSeededClips(in: app)
        let secret = card(containing: "Work token", in: app)
        XCTAssertTrue(secret.waitForExistence(timeout: timeout), "a secret's title is not hidden")
        XCTAssertFalse(secret.label.contains("ghp_8fK2"), "the value is: \(secret.label)")
    }
}
