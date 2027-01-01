// SPDX-License-Identifier: MIT
#if targetEnvironment(simulator)
import UIKit
import XCTest

/// The sample library in the App Store pictures and previews.
@MainActor
class StoreSetCase: MobileUITestCase {
    override func setUp() async throws {
        try await super.setUp()
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(
            env["PESTO_STORE_SET_SIM"] != nil && env["PESTO_STORE_SET_SIM"] == env["SIMULATOR_UDID"],
            "scripts/store-set.sh and scripts/store-film.sh run this on a Simulator of their own"
        )
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
    }

    /// A new picture shows a placeholder, and no collection, until its text was read. The first read is slow.
    func waitUntilPicturesAreDrawn(in app: XCUIApplication) {
        let pictures = cards(in: app).matching(NSPredicate(format: "label BEGINSWITH 'Image,'"))
        XCTAssertTrue(pictures.firstMatch.waitForExistence(timeout: timeout), app.debugDescription)
        let unread = cards(in: app)
            .matching(NSPredicate(format: "label BEGINSWITH 'Image,' AND NOT label CONTAINS ', in '"))
        XCTAssertTrue(waitForCondition(timeout: 90) { !unread.firstMatch.exists }, "every picture is drawn")
    }

    @discardableResult
    func launchLibrary(
        _ scene: String, handsClipsToKeyboard: Bool = false, moves: Bool = false, copied: String? = nil,
        copiesForReal: Bool = false, showsCopyButtons: Bool = true
    )
    -> XCUIApplication {
        var environment = [
            "PESTO_UITEST_SESSION": "store-\(scene)-\(UUID().uuidString)",
            "PESTO_UITEST_MARKETING_OPENING": "storeSet",
            "PESTO_UITEST_MARKETING_SCENE": scene,
            "PESTO_UITEST_READ_PICTURES": "1",
            "PESTO_UITEST_DEFAULT_uitestAuthenticationGranted": "true",
            "PESTO_UITEST_REAL_KEYBOARD": handsClipsToKeyboard ? "1" : "0"
        ]
        environment["PESTO_UITEST_CLIPBOARD"] = copied
        if copiesForReal { environment["PESTO_UITEST_REAL_PASTE"] = "1" }
        // A card has no Copy button while a tap copies.
        if !showsCopyButtons { environment["PESTO_UITEST_DEFAULT_cardTapAction"] = "copy" }
        let app = launch(environment: environment, arguments: moves ? ["-UITestMotion"] : [], seed: "marketing")
        waitForSeededClips(in: app, atLeast: 6)
        sleep(4)
        app.terminate()
        // From the Home Screen, so the status bar offers no way back to another app.
        XCUIDevice.shared.press(.home)
        app.launch()
        waitForSeededClips(in: app, atLeast: 6)
        if handsClipsToKeyboard {
            // The samples are saved oldest first: with the newest there, the keyboard gets them all.
            let newest = scene == "booking" ? Self.train : Self.address
            XCTAssertTrue(card(containing: newest, in: app).waitForExistence(timeout: timeout), app.debugDescription)
        }
        sleep(4)
        return app
    }
}
#endif
