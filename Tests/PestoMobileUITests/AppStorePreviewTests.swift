// SPDX-License-Identifier: MIT
import UIKit
import XCTest

@MainActor
final class AppStorePreviewTests: MobileUITestCase {
    func test_whenPreviewRuns_thenPasteAndPictureSearchWork() throws {
        try requirePreview(on: .phone)
        let copy = try XCTUnwrap(ProcessInfo.processInfo.environment["PESTO_STORE_PREVIEW_COPY"])
        XCUIDevice.shared.orientation = .portrait
        let app = launchPreview(copy: copy)
        let banner = element(MobileAccessibilityID.clipboardOffer, in: app)
        let paste = banner.buttons["Paste"].firstMatch
        let added = card(containing: copy, in: app)
        XCTAssertTrue(paste.waitForExistence(timeout: timeout), app.debugDescription)
        XCTAssertFalse(added.exists)
        startFootage()
        paste.tap()
        XCTAssertTrue(added.exists || added.waitForExistence(timeout: timeout))
        XCTAssertFalse(banner.exists)
        sleep(3)

        searchForGate(in: app, matchCount: 3)
        XCTAssertTrue(added.exists, "the newly saved note is a search result")
        sleep(2)
        let pictures = element(MobileAccessibilityID.chipRow, in: app).buttons["Pictures"].firstMatch
        XCTAssertTrue(pictures.exists)
        pictures.tap()
        XCTAssertTrue(added.waitForNonExistence(timeout: timeout))
        XCTAssertTrue(card(containing: "Image", in: app).exists)
        finishFootage()
    }

    func test_whenPreviewRunsOnIPad_thenTripAndPictureSearchWork() throws {
        try requirePreview(on: .pad)
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = launchPreview()
        let trip = element(MobileAccessibilityID.sidebar, in: app).staticTexts["Trip"].firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: timeout))
        startFootage()
        trip.tap()
        let packing = card(containing: "Packing list", in: app)
        XCTAssertTrue(packing.exists || packing.waitForExistence(timeout: timeout))
        sleep(2)
        searchForGate(in: app, matchCount: 2)
        sleep(2)
        openDetail(of: card(containing: "Image", in: app), in: app)
        finishFootage()
    }

    private func requirePreview(on idiom: UIUserInterfaceIdiom) throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PESTO_STORE_PREVIEW"] == "1", "run the preview script")
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == idiom, "requires the matching preview device")
    }

    private func launchPreview(copy: String? = nil) -> XCUIApplication {
        var environment = [
            "PESTO_UITEST_DEFAULT_appearanceMode": "light",
            "PESTO_UITEST_MARKETING_OPENING": "appStore",
            "PESTO_UITEST_READ_PICTURES": "1"
        ]
        environment["PESTO_UITEST_CLIPBOARD"] = copy
        let app = launch(environment: environment, arguments: ["-UITestMotion"], seed: "marketing")
        let pinned = cards(in: app).matching(NSPredicate(
            format: "label CONTAINS %@ AND label ENDSWITH %@", "Gate B7", "Pinned"
        )).firstMatch
        XCTAssertTrue(pinned.waitForExistence(timeout: 60))
        app.terminate()
        app.launch()
        XCTAssertTrue(card(containing: "Image", in: app).waitForExistence(timeout: timeout))
        return app
    }

    private func searchForGate(in app: XCUIApplication, matchCount: Int) {
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.exists || field.waitForExistence(timeout: timeout), app.debugDescription)
        field.tap()
        for character in "Gate" {
            field.typeText(String(character))
            Thread.sleep(forTimeInterval: 0.25)
        }
        let note = card(containing: "Gate B7", in: app)
        let image = card(containing: "Image", in: app)
        XCTAssertTrue(note.exists || note.waitForExistence(timeout: timeout))
        XCTAssertTrue(image.exists || image.waitForExistence(timeout: timeout))
        let packing = card(containing: "Packing list", in: app)
        XCTAssertTrue(!packing.exists || packing.waitForNonExistence(timeout: timeout))
        XCTAssertEqual(cards(in: app).count, matchCount, "Gate finds the matching notes and the picture")
        app.submitSearch(in: field)
    }

    private func startFootage() {
        sleep(2)
        markFootage("START")
        sleep(4)
    }

    private func finishFootage() {
        sleep(4)
        markFootage("END")
        sleep(6)
    }

    private func markFootage(_ name: String) {
        FileHandle.standardOutput.write(Data("PESTO_FOOTAGE_\(name)\n".utf8))
    }
}
