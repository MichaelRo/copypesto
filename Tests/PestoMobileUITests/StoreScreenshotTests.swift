// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// The App Store and website pictures (`docs/app-store-ios.md`, `docs/pictures.md`): light and dark, seeded.
/// `make pictures` runs this suite on an iPhone Pro Max and an iPad Pro 13-inch and exports the attachments.
@MainActor
final class StoreScreenshotTests: XCTestCase {
    private let timeout: TimeInterval = 60

    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
    }

    private func launch(
        opening: String = "appStore",
        appearance: String = "light",
        environment: [String: String] = [:]
    )
    -> XCUIApplication {
        let app = XCUIApplication()
        app.quietsInProcessLogging()
        app.launchArguments = ["-UITestMode", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["PESTO_UITEST_SESSION"] = "mobile-\(UUID().uuidString)"
        app.launchEnvironment["PESTO_UITEST_SEED"] = "marketing"
        app.launchEnvironment["PESTO_UITEST_DEFAULT_appearanceMode"] = appearance
        app.launchEnvironment["PESTO_UITEST_MARKETING_OPENING"] = opening
        app.launchEnvironment["PESTO_UITEST_READ_PICTURES"] = "1"
        for (key, value) in environment {
            app.launchEnvironment[key] = value
        }
        app.launch()
        return app
    }

    private func launchReady(
        opening: String = "appStore", appearance: String = "light", showsHandoff: Bool = false
    )
    -> XCUIApplication {
        let environment = showsHandoff ? ["PESTO_UITEST_MARKETING_HANDOFF": "1"] : [:]
        let app = launch(opening: opening, appearance: appearance, environment: environment)
        let pinnedGate = cards(in: app).matching(NSPredicate(
            format: "label CONTAINS %@ AND label ENDSWITH %@",
            "Gate B7",
            "Pinned"
        )).firstMatch
        XCTAssertTrue(pinnedGate.waitForExistence(timeout: timeout), "the marketing history finished seeding")
        // Open on the persisted library so cards begin loading media after the seed finishes writing it.
        app.terminate()
        app.launch()
        waitForLibrary(in: app)
        return app
    }

    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func cards(in app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: MobileAccessibilityID.clipCard)
    }

    private func card(containing text: String, in app: XCUIApplication) -> XCUIElement {
        cards(in: app).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func waitForLibrary(in app: XCUIApplication) {
        let deadline = Date.now.addingTimeInterval(timeout)
        while cards(in: app).count < 5, Date.now < deadline {
            _ = cards(in: app).firstMatch.waitForExistence(timeout: 0.5)
        }
        XCTAssertGreaterThanOrEqual(cards(in: app).count, 5, "the seeded clips are on cards")
        sleep(3)
    }

    /// The screen's own pixels are in the device's portrait orientation, so a landscape iPad is turned upright.
    private func uprightScreenshot() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let source = XCUIScreen.main.screenshot().image
        let flat = UIGraphicsImageRenderer(size: CGSize(
            width: source.size.width * source.scale, height: source.size.height * source.scale
        ), format: format).image { _ in
            source.draw(in: CGRect(
                x: 0, y: 0, width: source.size.width * source.scale, height: source.size.height * source.scale
            ))
        }
        let turn: CGFloat
        switch XCUIDevice.shared.orientation {
        case .landscapeLeft where flat.size.width < flat.size.height: turn = -.pi / 2
        case .landscapeRight where flat.size.width < flat.size.height: turn = .pi / 2
        default: return flat
        }
        let size = CGSize(width: flat.size.height, height: flat.size.width)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.translateBy(x: size.width / 2, y: size.height / 2)
            context.cgContext.rotate(by: turn)
            flat.draw(in: CGRect(
                x: -flat.size.width / 2, y: -flat.size.height / 2, width: flat.size.width, height: flat.size.height
            ))
        }
    }

    private func store(_ name: String) {
        let attachment = XCTAttachment(image: uprightScreenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func openDetail(of target: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
        sleep(1)
        let edit = app.buttons["Edit Details"]
        target.press(forDuration: 1.0)
        if !edit.waitForExistence(timeout: 5) {
            target.press(forDuration: 1.0)
        }
        XCTAssertTrue(edit.waitForExistence(timeout: timeout), "the long-press menu offers Edit Details")
        if !edit.isHittable || edit.frame.midY > app.frame.maxY - 80 { app.swipeUp() }
        edit.tap()
        XCTAssertTrue(element(MobileAccessibilityID.clipDetail, in: app).waitForExistence(timeout: timeout))
    }

    func test_onIPhone_storePictures() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pictures")
        let app = launchReady()
        XCTAssertTrue(card(containing: "Gate B7", in: app).isHittable)
        store("ios-store-iphone-01-library")

        let (field, searchKey) = captureSearchInPictures(in: app, name: "ios-store-iphone-02-search-in-pictures")

        openDetail(of: card(containing: "Packing list", in: app), in: app)
        XCTAssertTrue(element(MobileAccessibilityID.editTextButton, in: app).waitForExistence(timeout: timeout))
        sleep(1)
        store("ios-store-iphone-03-detail-edit-text")
        app.buttons["Done"].firstMatch.tap()

        captureFilterChips(in: app, searchField: field, searchKey: searchKey)
        captureCopyAs(in: app, name: "ios-store-iphone-06-copy-as")
        captureSnippetFill(in: app, name: "ios-store-iphone-07-snippet-fill")
    }

    func test_onIPhone_darkWebsitePictures() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pictures")
        captureIPhoneWebsitePictures(appearance: "dark", suffix: "dark")
    }

    func test_onIPhone_lightWebsitePictures() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pictures")
        captureIPhoneWebsitePictures(appearance: "light", suffix: "web-light")
    }

    private func captureIPhoneWebsitePictures(appearance: String, suffix: String) {
        let app = launchReady(appearance: appearance)
        XCTAssertTrue(card(containing: "Gate B7", in: app).isHittable)
        store("ios-store-iphone-01-library-\(suffix)")

        _ = captureSearchInPictures(in: app, name: "ios-store-iphone-02-search-in-pictures-\(suffix)")
        captureCopyAs(in: app, name: "ios-store-iphone-06-copy-as-\(suffix)")
        captureSnippetFill(in: app, name: "ios-store-iphone-07-snippet-fill-\(suffix)")
        app.terminate()

        let handoff = launchReady(appearance: appearance, showsHandoff: true)
        openDetail(of: card(containing: "Gate B7", in: handoff), in: handoff)
        let origin = handoff.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Notes · Synced from Mac"))
            .firstMatch
        XCTAssertTrue(
            origin.waitForExistence(timeout: timeout) && origin.isHittable,
            "the original app and sync device are both visible"
        )
        store("ios-store-iphone-08-handoff-\(suffix)")
    }

    private func captureSearchInPictures(in app: XCUIApplication, name: String) -> (XCUIElement, XCUIElement) {
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        // "Gate" is in a text clip and printed on the boarding pass: the picture shows beside the text it matches.
        field.typeText("Gate")
        let deadline = Date.now.addingTimeInterval(timeout)
        let gate = card(containing: "Gate B7", in: app)
        let picture = card(containing: "Image", in: app)
        while cards(in: app).count != 2 || !gate.exists || !picture.exists, Date.now < deadline {
            _ = picture.waitForExistence(timeout: 0.5)
        }
        XCTAssertEqual(cards(in: app).count, 2, "only the gate note and boarding pass match")
        XCTAssertTrue(gate.exists && picture.exists, "the picture's printed words are found by search")
        let searchKey = app.keyboards.buttons["Search"]
        if searchKey.exists { searchKey.tap() }
        sleep(2)
        store(name)
        app.dismissLibrarySearch()
        return (field, searchKey)
    }

    private func captureFilterChips(in app: XCUIApplication, searchField: XCUIElement, searchKey: XCUIElement) {
        searchField.tap()
        let linksChip = element(MobileAccessibilityID.chipRow, in: app).buttons["Links"].firstMatch
        XCTAssertTrue(linksChip.waitForExistence(timeout: timeout), "searching offers kind filter chips")
        linksChip.tap()
        XCTAssertTrue(card(containing: "Pesto User Guide", in: app).waitForExistence(timeout: timeout))
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForNonExistence(timeout: timeout))
        if searchKey.exists, searchKey.isEnabled { searchKey.tap() }
        sleep(1)
        store("ios-store-iphone-05-filter-chips")
        app.dismissLibrarySearch()
    }

    private func captureCopyAs(in app: XCUIApplication, name: String) {
        let note = card(containing: "Packing list", in: app)
        for _ in 0..<4 where !note.isHittable {
            app.swipeUp()
        }
        sleep(1)
        XCTAssertTrue(note.isHittable, "the packing list is visible")
        let copyAs = app.buttons["Copy As"].firstMatch
        note.press(forDuration: 1.0)
        if !copyAs.waitForExistence(timeout: 5) {
            note.press(forDuration: 1.0)
        }
        XCTAssertTrue(copyAs.waitForExistence(timeout: timeout), "a text clip's menu offers Copy As")
        copyAs.tap()
        XCTAssertTrue(app.buttons["UPPERCASE"].waitForExistence(timeout: timeout))
        sleep(1)
        store(name)
        app.buttons["Title Case"].firstMatch.tap()
    }

    private func captureSnippetFill(in app: XCUIApplication, name: String) {
        let snippet = card(containing: "Dinner invite", in: app)
        for _ in 0..<4 where !snippet.isHittable {
            app.swipeUp()
        }
        for _ in 0..<4 where !snippet.isHittable {
            app.swipeDown()
        }
        XCTAssertTrue(snippet.waitForExistence(timeout: timeout), "the seeded Dinner invite snippet should appear")
        snippet.tap()
        XCTAssertTrue(element(MobileAccessibilityID.snippetFillSheet, in: app).waitForExistence(timeout: timeout))
        sleep(1)
        store(name)
        app.buttons["Cancel"].firstMatch.tap()
    }

    func test_onIPhone_storePictureOfTheWelcomeSync() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pictures")
        let app = launch(environment: ["PESTO_UITEST_DEFAULT_uitestShowsWelcome": "true"])
        for identifier in [MobileAccessibilityID.welcomeKeepStep, MobileAccessibilityID.welcomeChoicesStep] {
            XCTAssertTrue(element(identifier, in: app).waitForExistence(timeout: timeout))
            element(MobileAccessibilityID.welcomeContinue, in: app).tap()
        }
        XCTAssertTrue(element(MobileAccessibilityID.welcomeSyncStep, in: app).waitForExistence(timeout: timeout))
        sleep(2)
        store("ios-store-iphone-04-welcome-sync")
    }

    func test_onIPad_storePictures() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "the iPad pictures")
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = launchReady()
        let sidebar = element(MobileAccessibilityID.sidebar, in: app)
        XCTAssertTrue(sidebar.waitForExistence(timeout: timeout))
        let trip = sidebar.staticTexts["Trip"]
        XCTAssertTrue(trip.waitForExistence(timeout: timeout), "the collection is in the sidebar")
        sleep(2)
        XCTAssertTrue(card(containing: "Gate B7", in: app).isHittable)
        store("ios-store-ipad-01-library")

        trip.tap()
        XCTAssertTrue(card(containing: "Pesto User Guide", in: app).waitForExistence(timeout: timeout))
        sleep(2)
        store("ios-store-ipad-02-collection")

        captureIPadInspectorAndRules(
            in: app,
            inspectorName: "ios-store-ipad-03-inspector",
            rulesName: "ios-store-ipad-04-smart-collection-rules"
        )
    }

    func test_onIPad_darkWebsitePictures() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "the iPad pictures")
        captureIPadWebsitePictures(appearance: "dark", suffix: "dark")
    }

    func test_onIPad_lightWebsitePictures() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "the iPad pictures")
        captureIPadWebsitePictures(appearance: "light", suffix: "web-light")
    }

    private func captureIPadWebsitePictures(appearance: String, suffix: String) {
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        let app = launchReady(opening: "web", appearance: appearance)
        let sidebar = element(MobileAccessibilityID.sidebar, in: app)
        XCTAssertTrue(sidebar.waitForExistence(timeout: timeout))
        let trip = sidebar.staticTexts["Trip"]
        XCTAssertTrue(trip.waitForExistence(timeout: timeout), "the collection is in the sidebar")
        sleep(2)
        store("ios-store-ipad-01-library-\(suffix)")

        trip.tap()
        XCTAssertTrue(card(containing: "Pesto User Guide", in: app).waitForExistence(timeout: timeout))
        captureIPadInspectorAndRules(
            in: app,
            inspectorName: "ios-store-ipad-03-inspector-\(suffix)",
            rulesName: "ios-store-ipad-04-smart-collection-rules-\(suffix)"
        )
    }

    private func captureIPadInspectorAndRules(
        in app: XCUIApplication,
        inspectorName: String,
        rulesName: String
    ) {
        openDetail(of: card(containing: "Pesto User Guide", in: app), in: app)
        sleep(2)
        store(inspectorName)

        app.buttons["New Collection"].firstMatch.tap()
        let name = element(MobileAccessibilityID.collectionNameField, in: app)
        XCTAssertTrue(name.waitForExistence(timeout: timeout))
        name.typeText("Web links")
        app.buttons["Smart"].firstMatch.tap()
        let value = element(MobileAccessibilityID.smartRuleValue, in: app)
        XCTAssertTrue(value.waitForExistence(timeout: timeout), "a smart collection asks for a rule")
        value.tap()
        app.buttons["Link"].firstMatch.tap()
        let hideKeyboard = app.keyboards.buttons["Hide keyboard"]
        if hideKeyboard.exists, hideKeyboard.isHittable { hideKeyboard.tap() }
        sleep(1)
        store(rulesName)
    }
}
