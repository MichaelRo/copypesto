// SPDX-License-Identifier: MIT
import XCTest

/// A photo of a bank card is a secret like its number typed out (ADR 0003): the shelf covers it with the lock, the
/// mask and a Card badge before any thumbnail is drawn, and Show draws the picture in place after authentication.
final class SecretPictureUITests: PestoUITestCase {
    private func openShelf(authenticationGranted: Bool) {
        launch(seed: "secretPicture", defaults: [
            "hasOnboarded": "true",
            "uitestAuthenticationGranted": authenticationGranted ? "true" : "false"
        ])
        showOverlay()
    }

    private var coveredPicture: XCUIElement {
        card(containing: "4242")
    }

    private var isPictureShown: Bool {
        ((coveredPicture.value as? String) ?? "").contains("picture shown")
    }

    func test_aPhotoOfACard_isCoveredWithNoThumbnail_andShowDrawsThePicture() {
        openShelf(authenticationGranted: true)
        XCTAssertTrue(coveredPicture.waitUntilExists(timeout: 30), "the photo of a card is not covered on the shelf")
        XCTAssertFalse(isPictureShown, "a thumbnail is drawn under the cover")
        capture("secret-picture-covered")

        coveredPicture.rightClick()
        app.menuItems["Show"].click()

        let shown = NSPredicate { _, _ in self.isPictureShown }
        wait(for: [XCTNSPredicateExpectation(predicate: shown, object: nil)], timeout: 10)
        capture("secret-picture-shown")

        coveredPicture.rightClick()
        XCTAssertTrue(app.menuItems["Hide Again"].waitUntilExists(timeout: 5))
        app.menuItems["Hide Again"].click()
        let hidden = NSPredicate { _, _ in !self.isPictureShown }
        wait(for: [XCTNSPredicateExpectation(predicate: hidden, object: nil)], timeout: 5)
    }

    func test_aPhotoOfACard_staysCovered_whenAuthenticationIsRefused() {
        openShelf(authenticationGranted: false)
        XCTAssertTrue(coveredPicture.waitUntilExists(timeout: 30))

        coveredPicture.rightClick()
        app.menuItems["Show"].click()
        RunLoop.current.run(until: Date().addingTimeInterval(2))

        XCTAssertFalse(isPictureShown, "the picture was shown without authentication")
    }

    func test_hardMatcherNotASecret_requiresWarningConfirmation_cancelKeepsMasked_showAnywayUnmasks() {
        openShelf(authenticationGranted: true)
        XCTAssertTrue(coveredPicture.waitUntilExists(timeout: 30))

        coveredPicture.rightClick()
        chooseMenuItem("Privacy", "Not a Secret")
        let showAnyway = element(AccessibilityID.hardSecretConfirmButton)
        let cancel = element(AccessibilityID.hardSecretCancelButton)
        XCTAssertTrue(showAnyway.waitUntilExists(timeout: 5), "hard-matcher Not a Secret must show in-shelf warning")
        XCTAssertTrue(cancel.exists)
        XCTAssertTrue(
            overlay.frame.contains(showAnyway.frame),
            "confirmation must sit inside the shelf overlay (not a centered modal): \(showAnyway.frame)"
        )

        // Escape cancels the in-shelf confirmation without dismissing the shelf.
        overlay.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(showAnyway, timeout: 5, "Escape should dismiss the in-shelf confirmation")
        XCTAssertTrue(overlay.exists, "Escape from confirmation must keep the shelf open")
        XCTAssertTrue(coveredPicture.waitUntilExists(timeout: 5), "cancelling must keep the card masked")
        XCTAssertFalse(isPictureShown, "cancelling must not reveal the picture")

        // Clicking Cancel also keeps the card masked.
        coveredPicture.rightClick()
        chooseMenuItem("Privacy", "Not a Secret")
        XCTAssertTrue(cancel.waitUntilExists(timeout: 5))
        cancel.click()
        waitForNonExistence(showAnyway, timeout: 5, "Cancel should dismiss the in-shelf confirmation")
        XCTAssertFalse(isPictureShown, "clicking Cancel must not reveal the picture")

        // Pressing Return confirms Show Anyway and unmasks this clip inside the shelf.
        coveredPicture.rightClick()
        chooseMenuItem("Privacy", "Not a Secret")
        XCTAssertTrue(showAnyway.waitUntilExists(timeout: 5))
        overlay.typeKey(.return, modifierFlags: [])

        waitForNonExistence(coveredPicture, timeout: 10, "confirming with Return should unmask this clip")
        XCTAssertTrue(
            card(containing: "image").waitUntilExists(timeout: 10),
            "unmasked card photo should now appear as an ordinary image card"
        )
    }

    func test_hardMatcherNotASecret_fitsInsideCompactShelfWithoutClipping() {
        launch(seed: "secretPicture", defaults: [
            "hasOnboarded": "true",
            "cardSize": "compact",
            "uitestAuthenticationGranted": "true"
        ])
        showOverlay()
        XCTAssertTrue(coveredPicture.waitUntilExists(timeout: 30))

        coveredPicture.rightClick()
        chooseMenuItem("Privacy", "Not a Secret")
        let confirmCard = element(AccessibilityID.hardSecretConfirmationCard)
        let showAnyway = element(AccessibilityID.hardSecretConfirmButton)
        let cancel = element(AccessibilityID.hardSecretCancelButton)
        XCTAssertTrue(confirmCard.waitUntilExists(timeout: 5))
        XCTAssertTrue(showAnyway.waitUntilExists(timeout: 5))
        XCTAssertTrue(cancel.exists)
        XCTAssertTrue(
            overlay.frame.contains(confirmCard.frame)
                && overlay.frame.contains(showAnyway.frame)
                && overlay.frame.contains(cancel.frame),
            "confirmation card and buttons must fit inside compact shelf bounds: \(confirmCard.frame)"
        )
        overlay.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(showAnyway, timeout: 5, "Escape should dismiss compact shelf confirmation")
    }

    func test_plainPicture_treatAsSecretCoversCard_andNotASecretRestoresIt() {
        launch(seed: "basic", defaults: [
            "hasOnboarded": "true",
            "uitestAuthenticationGranted": "true"
        ])
        showOverlay()
        let picture = card(containing: "image")
        XCTAssertTrue(picture.waitUntilExists(timeout: 10), "basic seed has an image card")

        picture.rightClick()
        chooseMenuItem("Privacy", "Treat as Secret")
        let hidden = cards.matching(NSPredicate(format: "label CONTAINS[c] 'secret' AND label CONTAINS[c] 'hidden'"))
            .firstMatch
        XCTAssertTrue(hidden.waitUntilExists(timeout: 10), "Treat as Secret must cover a picture card")

        hidden.rightClick()
        chooseMenuItem("Privacy", "Not a Secret")
        waitForNonExistence(hidden, timeout: 10, "Not a Secret must remove the hidden secret cover")
        XCTAssertTrue(card(containing: "image").waitUntilExists(timeout: 10), "Not a Secret must restore the picture")
    }
}
