// SPDX-License-Identifier: MIT
import XCTest

/// A photo of a bank card is a secret like its number typed out (ADR 0091): the shelf covers it with the lock, the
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
        chooseMenuItem("Privacy", "Hide Again")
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
}
