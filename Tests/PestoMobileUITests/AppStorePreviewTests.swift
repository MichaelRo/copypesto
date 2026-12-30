// SPDX-License-Identifier: MIT
import UIKit
import XCTest

@MainActor
final class AppStorePreviewTests: MobileUITestCase {
    private var isWebPreview: Bool {
        ProcessInfo.processInfo.environment["PESTO_WEB_PREVIEW"] == "1"
    }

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
        if isWebPreview {
            findSavedNote(added, in: app)
            finishFootage()
            return
        }
        sleep(1)

        searchForGate(in: app, matchCount: 6)
        XCTAssertTrue(added.exists, "the newly saved note is a search result")
        sleep(1)
        let pictures = element(MobileAccessibilityID.chipRow, in: app).buttons["Pictures"].firstMatch
        XCTAssertTrue(pictures.exists)
        pictures.tap()
        XCTAssertTrue(added.waitForNonExistence(timeout: timeout))
        let pass = card(containing: "Image", in: app)
        XCTAssertTrue(pass.exists)
        openDetail(of: pass, in: app)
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
        pause(store: 1, web: 0.45)
        searchForGate(in: app, matchCount: isWebPreview ? 2 : 5)
        pause(store: 2, web: 0.55)
        let image = card(containing: "Image", in: app)
        if isWebPreview {
            openWebDetail(of: image, in: app)
        } else {
            openDetail(of: image, in: app)
        }
        finishFootage()
    }

    func test_whenOrganizingATrip_thenCopyFlightAndGateTogether() throws {
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        try requirePreview(on: pad ? .pad : .phone)
        XCUIDevice.shared.orientation = pad ? .landscapeLeft : .portrait
        let app = launchPreview()
        let flight = "Flight PS 142 to Genoa at 2:05 PM"
        element(MobileAccessibilityID.newNoteButton, in: app).tap()
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: timeout), app.debugDescription)
        editor.tap()
        editor.typeText(flight)
        app.buttons["Save"].firstMatch.tap()
        let booking = card(containing: flight, in: app)
        XCTAssertTrue(booking.waitForExistence(timeout: timeout), app.debugDescription)
        let trip = pad ? element(MobileAccessibilityID.sidebar, in: app).staticTexts["Trip"].firstMatch
            : element(MobileAccessibilityID.chipRow, in: app).buttons["Trip"].firstMatch
        XCTAssertTrue(trip.exists)
        startFootage()
        withoutIdleAnimationWait(in: app) {
            booking.press(forDuration: 1)
            movieTap(app.buttons["Add to Collection"].firstMatch, in: app)
            movieTap(app.buttons["Trip"].firstMatch, in: app)
        }
        movieTap(trip, in: app)
        XCTAssertTrue(booking.exists)
        XCTAssertFalse(card(containing: "#2F7A49", in: app).exists)
        movieTap(element(MobileAccessibilityID.selectClipsButton, in: app), in: app)
        movieTap(booking, in: app)
        movieTap(pinnedGate(in: app), in: app)
        XCTAssertTrue(app.staticTexts["2 clips selected"].exists, app.debugDescription)
        movieTap(element(MobileAccessibilityID.copyAllButton, in: app), in: app)
        XCTAssertTrue(app.staticTexts["Copied"].firstMatch.waitForExistence(timeout: 2), app.debugDescription)
        finishFootage()
    }

    private func movieTap(_ target: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(target.exists || target.waitForExistence(timeout: 3), app.debugDescription)
        Thread.sleep(forTimeInterval: 0.8)
        let frame = target.frame
        markFootage("TAP \(Int(frame.midX)) \(Int(frame.midY))")
        target.tap()
    }

    private func requirePreview(on idiom: UIUserInterfaceIdiom) throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PESTO_STORE_PREVIEW"] == "1", "run the preview script")
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == idiom, "requires the matching preview device")
    }

    private func pinnedGate(in app: XCUIApplication) -> XCUIElement {
        cards(in: app).matching(NSPredicate(
            format: "label CONTAINS %@ AND label ENDSWITH %@", "Gate B7", "Pinned"
        )).firstMatch
    }

    private func launchPreview(copy: String? = nil) -> XCUIApplication {
        var environment = [
            "PESTO_UITEST_DEFAULT_appearanceMode": ProcessInfo.processInfo
                .environment["PESTO_PREVIEW_APPEARANCE"] ?? "light",
            "PESTO_UITEST_MARKETING_OPENING": isWebPreview ? "appStore" : "storePreview",
            "PESTO_UITEST_READ_PICTURES": "1"
        ]
        environment["PESTO_UITEST_CLIPBOARD"] = copy
        let app = launch(environment: environment, arguments: ["-UITestMotion"], seed: "marketing")
        XCTAssertTrue(pinnedGate(in: app).waitForExistence(timeout: 120))
        app.terminate()
        app.launch()
        XCTAssertTrue(card(containing: "Image", in: app).waitForExistence(timeout: timeout))
        return app
    }

    private func findSavedNote(_ added: XCUIElement, in app: XCUIApplication) {
        Thread.sleep(forTimeInterval: 1.65)
        let field = app.searchFields.firstMatch
        field.tap()
        typeQuery("noon", into: field, in: app)
        XCTAssertTrue(card(containing: "Image", in: app).waitForNonExistence(timeout: timeout))
        app.submitSearch(in: field)
        XCTAssertEqual(cards(in: app).count, 1)
        XCTAssertTrue(added.exists)
    }

    private func typeQuery(_ query: String, into field: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: timeout))
        var prefix = ""
        for character in query {
            field.typeText(String(character))
            prefix.append(character)
            XCTAssertEqual(field.value as? String, prefix)
            if !isWebPreview {
                let checkpoint = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                checkpoint.name = "Search-\(prefix.count)"
                checkpoint.lifetime = .keepAlways
                add(checkpoint)
                Thread.sleep(forTimeInterval: prefix == query ? 0.55 : 0.42)
            }
        }
    }

    private func searchForGate(in app: XCUIApplication, matchCount: Int) {
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.exists || field.waitForExistence(timeout: timeout), app.debugDescription)
        field.tap()
        typeQuery("Gate", into: field, in: app)
        let note = pinnedGate(in: app)
        let image = card(containing: "Image", in: app)
        XCTAssertTrue(note.exists || note.waitForExistence(timeout: timeout))
        XCTAssertTrue(image.exists || image.waitForExistence(timeout: timeout))
        let packing = card(containing: "Packing list", in: app)
        XCTAssertTrue(!packing.exists || packing.waitForNonExistence(timeout: timeout))
        XCTAssertEqual(cards(in: app).count, matchCount, "Gate finds the matching notes and the picture")
        app.submitSearch(in: field)
    }

    private func openWebDetail(of target: XCUIElement, in app: XCUIApplication) {
        withoutIdleAnimationWait(in: app) {
            target.press(forDuration: 0.7)
            let edit = app.buttons["Edit"].firstMatch
            let details = app.buttons["Details"].firstMatch
            let item = edit.waitForExistence(timeout: timeout) ? edit : details
            XCTAssertTrue(item.exists || item.waitForExistence(timeout: 2))
            item.tap()
        }
        let detail = element(MobileAccessibilityID.clipDetail, in: app)
        XCTAssertTrue(detail.exists || detail.waitForExistence(timeout: timeout))
    }

    private func pause(store: UInt32, web: TimeInterval) {
        if isWebPreview {
            Thread.sleep(forTimeInterval: web)
        } else {
            sleep(store)
        }
    }

    private func startFootage() {
        sleep(2)
        markFootage("START")
        sleep(4)
    }

    private func finishFootage() {
        pause(store: 4, web: 2.0)
        markFootage("END")
        pause(store: 6, web: 0.3)
    }

    private func markFootage(_ name: String) {
        FileHandle.standardOutput.write(Data("PESTO_FOOTAGE_\(name)\n".utf8))
    }
}
