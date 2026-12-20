// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// A photo of a bank card is a secret like its number typed out: the library covers it with the lock, a Card badge
/// and no thumbnail, and Show draws the picture only after authentication (ADR 0003). The picture's text is read by
/// the real recognizer, two groups to a line.
@MainActor
final class SecretPictureUITests: MobileUITestCase {
    private func launchWithCardPicture(authenticationGranted: Bool) -> XCUIApplication {
        launch(environment: [
            "PESTO_UITEST_PICTURE_CARD": "1",
            "PESTO_UITEST_READ_PICTURES": "1",
            "PESTO_UITEST_DEFAULT_uitestAuthenticationGranted": authenticationGranted ? "true" : "false"
        ])
    }

    private func button(_ label: String, in scope: XCUIElement) -> XCUIElement {
        scope.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    func test_whenAPictureHoldsACardNumber_thenItsCardIsCoveredAndShowDrawsThePicture() {
        let app = launchWithCardPicture(authenticationGranted: true)
        let hidden = card(containing: "Hidden picture", in: app)
        XCTAssertTrue(hidden.waitForExistence(timeout: 60), "the photo of a card is hidden, not drawn")
        XCTAssertTrue(hidden.label.contains("Card"), "the badge names what it holds: \(hidden.label)")
        XCTAssertFalse(hidden.label.contains("×"), "a covered card says nothing of the picture, its size included")
        capture("secret-picture-covered")

        let show = button("Show", in: card(containing: "Hidden picture", in: app))
        XCTAssertTrue(show.waitForExistence(timeout: timeout))
        show.tap()

        let hide = button("Hide", in: card(containing: "icture", in: app))
        XCTAssertTrue(hide.waitForExistence(timeout: timeout), "Show asked and drew the picture in place")
        XCTAssertFalse(card(containing: "Hidden picture", in: app).exists)
        capture("secret-picture-shown")

        // Inside a card, the button reports the card's frame to XCUITest, so its own corner is tapped.
        hide.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.12)).tap()
        XCTAssertTrue(card(containing: "Hidden picture", in: app).waitForExistence(timeout: timeout))
    }

    func test_whenAuthenticationIsRefused_thenThePictureStaysCovered() {
        let app = launchWithCardPicture(authenticationGranted: false)
        XCTAssertTrue(card(containing: "Hidden picture", in: app).waitForExistence(timeout: 60))
        let show = button("Show", in: card(containing: "Hidden picture", in: app))
        XCTAssertTrue(show.waitForExistence(timeout: timeout))
        show.tap()
        XCTAssertFalse(
            button("Hide", in: card(containing: "icture", in: app)).waitForExistence(timeout: 3),
            "a refusal shows nothing"
        )
        XCTAssertTrue(card(containing: "Hidden picture", in: app).exists)
    }

    func test_whenHardMatcherNotASecretChosen_thenWarningDialogProtectsClipUntilConfirmed() {
        let app = launchWithCardPicture(authenticationGranted: true)
        let hidden = card(containing: "Hidden picture", in: app)
        XCTAssertTrue(hidden.waitForExistence(timeout: 60))

        openDetail(of: hidden, in: app)
        let more = app.buttons["More"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: timeout))
        more.tap()
        let notASecret = app.buttons["Not a Secret"].firstMatch
        XCTAssertTrue(notASecret.waitForExistence(timeout: timeout))
        notASecret.tap()

        let showAnyway = app.buttons["Show Anyway"].firstMatch
        XCTAssertTrue(showAnyway.waitForExistence(timeout: timeout), "warning confirmation must appear")
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.exists)
        cancel.tap()
        XCTAssertTrue(showAnyway.waitForNonExistence(timeout: timeout), "cancelling should dismiss confirmation")
        XCTAssertTrue(
            button("Show", in: app).waitForExistence(timeout: timeout),
            "cancelling must keep the secret picture covered"
        )

        more.tap()
        XCTAssertTrue(notASecret.waitForExistence(timeout: timeout))
        notASecret.tap()
        XCTAssertTrue(showAnyway.waitForExistence(timeout: timeout))
        showAnyway.tap()
        XCTAssertTrue(showAnyway.waitForNonExistence(timeout: timeout), "confirmation dialog should dismiss")

        if UIDevice.current.userInterfaceIdiom == .phone {
            let done = app.buttons["Done"].firstMatch
            XCTAssertTrue(done.waitForExistence(timeout: timeout), "Done button should dismiss Clip Detail on iPhone")
            done.tap()
        }
        XCTAssertTrue(
            card(containing: "Hidden picture", in: app).waitForNonExistence(timeout: timeout),
            "confirming Show Anyway must unmask the clip"
        )
        XCTAssertTrue(
            card(containing: "Picture", in: app).waitForExistence(timeout: timeout),
            "unmasked card photo should now appear as a regular picture card"
        )
    }
}
