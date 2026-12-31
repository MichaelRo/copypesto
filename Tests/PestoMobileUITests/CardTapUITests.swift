// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// "When you tap a clip" set to Open: a picture opens in Preview, everything else in Clip Details, and the card's own
/// button copies. The default, a tap that copies, is in `LibrarySmokeUITests`.
@MainActor
final class CardTapUITests: MobileUITestCase {
    private static let opensOnTap = ["PESTO_UITEST_DEFAULT_cardTapAction": "open"]

    /// A card speaks as one element, so its button is tapped where it is drawn.
    private func tapCopyButton(of card: XCUIElement) {
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.9)).tap()
    }

    func test_whenTapsOpen_thenTextOpensInDetailsAndItsButtonCopies() {
        let app = launch(environment: Self.opensOnTap)
        waitForSeededClips(in: app)
        let note = card(containing: "Packing list", in: app)
        capture("tap-opens-library")

        tapCopyButton(of: note)
        XCTAssertTrue(
            element(MobileAccessibilityID.noticeBanner, in: app).waitForExistence(timeout: timeout),
            "the card's button copies"
        )
        XCTAssertFalse(element(MobileAccessibilityID.clipDetail, in: app).exists, "and opens nothing")

        note.tap()
        XCTAssertTrue(element(MobileAccessibilityID.clipDetail, in: app).waitForExistence(timeout: timeout))
        XCTAssertFalse(element(MobileAccessibilityID.clipPreview, in: app).exists)
        capture("tap-opens-details")
    }

    func test_whenTapsOpen_thenAPictureOpensInPreviewAndCopySaysSo() {
        let app = launch(environment: Self.opensOnTap.merging(["PESTO_UITEST_PICTURE_TEXT": "1"]) { $1 })
        waitForSeededClips(in: app)
        let picture = card(containing: "icture", in: app)
        XCTAssertTrue(picture.waitForExistence(timeout: timeout))
        capture("tap-opens-picture-card")

        picture.tap()
        XCTAssertTrue(element(MobileAccessibilityID.clipPreview, in: app).waitForExistence(timeout: timeout))
        XCTAssertFalse(element(MobileAccessibilityID.clipDetail, in: app).exists)
        app.buttons["Copy"].firstMatch.tap()
        // The library under an iPad sheet draws the banner too, out of reach.
        let banners = app.descendants(matching: .any).matching(identifier: MobileAccessibilityID.noticeBanner)
        XCTAssertTrue(
            waitForCondition(timeout: timeout) { banners.allElementsBoundByIndex.contains(where: \.isHittable) },
            "the preview itself says the picture was copied"
        )
        capture("tap-opens-preview")
    }

    func test_whenTapsOpen_thenASecretOpensCoveredAndItsNoteWaitsForShow() {
        let app = launch(environment: Self.opensOnTap.merging(
            ["PESTO_UITEST_DEFAULT_uitestAuthenticationGranted": "true"]
        ) { $1 })
        waitForSeededClips(in: app)
        let secret = card(containing: "ghp_", in: app)
        XCTAssertTrue(secret.waitForExistence(timeout: timeout))

        secret.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        XCTAssertTrue(element(MobileAccessibilityID.clipDetail, in: app).waitForExistence(timeout: timeout))
        XCTAssertTrue(element(MobileAccessibilityID.hiddenNoteLine, in: app).waitForExistence(timeout: timeout))
        XCTAssertFalse(element(MobileAccessibilityID.clipNoteField, in: app).exists)
        XCTAssertTrue(element(MobileAccessibilityID.addTagButton, in: app).exists, "tags stay")
        capture("tap-opens-secret-details")

        app.buttons["Show"].firstMatch.tap()
        XCTAssertTrue(element(MobileAccessibilityID.clipNoteField, in: app).waitForExistence(timeout: timeout))
        capture("tap-opens-secret-shown")
    }

    func test_whenTapsOpenAtTheLargestText_thenTheButtonStillCopies() {
        let app = launch(
            environment: Self.opensOnTap,
            arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        )
        let first = cards(in: app).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: timeout), "a card shows, though few fit at this size")
        capture("tap-opens-largest-text")
        first.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -20, dy: -20)).tap()
        XCTAssertTrue(element(MobileAccessibilityID.noticeBanner, in: app).waitForExistence(timeout: timeout))
        XCTAssertFalse(element(MobileAccessibilityID.clipDetail, in: app).exists)
    }

    func test_whenTapsOpenInTheDark_thenEveryKindOfCardShowsItsButton() {
        let app = launch(environment: Self.opensOnTap.merging([
            "PESTO_UITEST_SEED": "marketing", "PESTO_UITEST_DEFAULT_appearanceMode": "dark"
        ]) { $1 })
        XCTAssertTrue(cards(in: app).firstMatch.waitForExistence(timeout: timeout))
        capture("tap-opens-sample-library")
        app.swipeUp()
        capture("tap-opens-sample-library-below")
    }

    func test_whenOpenIsChosenInSettings_thenCardsOnScreenFollow() {
        let app = launch()
        waitForSeededClips(in: app)
        openSettings("history", in: app)
        let picker = element(MobileAccessibilityID.cardTapPicker, in: app)
        for _ in 0..<4 where !picker.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(picker.waitForExistence(timeout: timeout))
        XCTAssertEqual(picker.buttons.allElementsBoundByIndex.map(\.label), ["Copy", "Open"])
        XCTAssertTrue(picker.buttons["Copy"].isSelected)
        picker.buttons["Open"].tap()
        XCTAssertTrue(picker.buttons["Open"].isSelected)
        capture("tap-setting")
        tapDone(in: app)

        card(containing: "Packing list", in: app).tap()
        XCTAssertTrue(element(MobileAccessibilityID.clipDetail, in: app).waitForExistence(timeout: timeout))
    }

    func test_whenASnippetIsCopiedFromItsPreview_thenItsQuestionsAppearThere() {
        let app = launch()
        waitForSeededClips(in: app)
        element(MobileAccessibilityID.newNoteButton, in: app).tap()
        let note = app.textViews.firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: timeout))
        note.tap()
        note.typeText("Booking for {{input:Name}}\nTwo people\nBy the window\nAt eight")
        app.buttons["Save"].firstMatch.tap()

        let snippet = card(containing: "Booking for", in: app)
        XCTAssertTrue(snippet.waitForExistence(timeout: timeout))
        chooseContextMenuItem("Pin", on: snippet, in: app)
        chooseContextMenuItem("Preview", on: snippet, in: app)
        XCTAssertTrue(element(MobileAccessibilityID.clipPreview, in: app).waitForExistence(timeout: timeout))
        app.buttons["Copy"].firstMatch.tap()
        XCTAssertTrue(
            element(MobileAccessibilityID.snippetFillSheet, in: app).waitForExistence(timeout: timeout),
            "the questions show over the preview"
        )
    }
}
