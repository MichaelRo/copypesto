// SPDX-License-Identifier: MIT
import XCTest

final class ChapterFramesTests: PestoUITestCase {
    private func start(importing: Bool = false, ai: Bool = false, backup: Bool = false) throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PESTO_CHAPTER_FRAMES"] == "1")
        launch(
            seed: "lunchRush",
            defaults: [
                "hasOnboarded": "true", "cardSize": "large", "accentColorHex": "brand",
                "linkPreviewsEnabled": "false", "appearanceMode": movieAppearance
            ],
            backdrop: "plain", importFixture: importing ? "paste" : nil, aiFixture: ai, backupFixture: backup
        )
        XCTAssertTrue(element("marketing-backdrop").waitUntilExists(timeout: 10))
    }

    private func frame(_ name: String) {
        let backdrop = element("marketing-backdrop")
        XCTAssertEqual(app.state, .runningForeground)
        Thread.sleep(forTimeInterval: 0.45)
        let attachment = XCTAttachment(image: backdrop.screenshot().image)
        attachment.name = "chapter-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func test_whenBrowsingSupplierLinks_thenInvoiceIsSearchable() throws {
        try start()
        showOverlay()
        let links = element(AccessibilityID.collectionChip("Supplier links"))
        XCTAssertTrue(links.waitUntilExists(timeout: 5))
        links.click()
        parkPointer()
        frame("collection")
        links.click()
        element(AccessibilityID.searchButton).click()
        overlay.typeText("invoice")
        parkPointer()
        frame("invoice")
    }

    func test_whenBackupAndSyncAreActive_thenBothShowStatus() throws {
        let folder = workDirectory.appendingPathComponent("Daily Backups", isDirectory: true)
        try start(backup: true)
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        XCTAssertTrue(files.contains { $0.pathExtension == "pestobackup" })
        send(.openSettingsAtData)
        let save = element(AccessibilityID.autoBackupNowButton)
        XCTAssertTrue(save.waitUntilExists(timeout: 10))
        frame("data")
        save.click()
        Thread.sleep(forTimeInterval: 2)
        frame("backup")
        element(AccessibilityID.syncSwitch).click()
        let enable = element(AccessibilityID.syncTurnOnButton)
        XCTAssertTrue(enable.waitUntilExists(timeout: 5))
        enable.click()
        guard app.staticTexts["Your Recovery Key"].waitUntilExists(timeout: 10) else {
            return XCTFail("Missing sync confirmation")
        }
        app.buttons["Done"].click()
        guard element(AccessibilityID.syncStatus).waitUntilExists(timeout: 10),
              !app.staticTexts["Your Recovery Key"].exists else { return XCTFail("Sync did not finish setup") }
        Thread.sleep(forTimeInterval: 1)
        frame("sync")
    }

    func test_whenImportIsAccepted_thenPasteShowsAPreview() throws {
        try start(importing: true)
        showOverlay()
        let button = element(AccessibilityID.importOfferImportButton)
        XCTAssertTrue(button.waitUntilExists(timeout: 5))
        parkPointer()
        frame("offer")
        button.click()
        XCTAssertTrue(element(AccessibilityID.importPreviewSheet).waitUntilExists(timeout: 10))
        frame("preview")
    }

    func test_whenACardIsPinned_thenItCanBeTransformed() throws {
        try start()
        copyToClipboard("meeting agenda")
        Thread.sleep(forTimeInterval: 0.5)
        copyToClipboard("field notes")
        showOverlay()
        let notes = card(containing: "field notes")
        XCTAssertTrue(notes.waitUntilExists(timeout: 5))
        parkPointer()
        frame("shelf")
        overlay.typeKey(.space, modifierFlags: [])
        overlay.typeKey(.rightArrow, modifierFlags: [])
        overlay.typeKey(.space, modifierFlags: [])
        let pin = element(AccessibilityID.pinSelectedButton)
        XCTAssertTrue(pin.waitUntilExists(timeout: 5))
        pin.hover()
        frame("pin")
        pin.click()
        let pinned = app.buttons["Pinned clips"].firstMatch
        XCTAssertTrue(pinned.waitUntilExists(timeout: 5))
        pinned.click()
        XCTAssertTrue(notes.waitUntilExists(timeout: 5))
        parkPointer()
        frame("pinned")
        notes.rightClick()
        app.menuItems["Paste As…"].firstMatch.hover()
        let title = app.menuItems["Title Case"].firstMatch
        XCTAssertTrue(title.waitUntilExists(timeout: 5))
        title.hover()
        frame("title")
        title.click()
        XCTAssertEqual(waitForPaste(count: 1), ["Field Notes"])
    }

    func test_whenSummarizeIsChosen_thenTheResultOffersPaste() throws {
        try start(ai: true)
        copyToClipboard(
            "Launch moved to May 14. " +
                "The final accessibility review turned up two keyboard issues. " +
                "Engineering will ship a fix on Monday. " +
                "Please hold the newsletter and update the release calendar before the team meeting."
        )
        showOverlay()
        let update = card(containing: "Launch moved")
        XCTAssertTrue(update.waitUntilExists(timeout: 5))
        parkPointer()
        frame("update")
        update.rightClick()
        let menu = app.menuItems["AI Actions"].firstMatch
        if menu.waitUntilExists(timeout: 2) { menu.hover() }
        let points = app.menus.containing(.menuItem, identifier: "Key Points").firstMatch.menuItems["Summarize"]
            .firstMatch
        XCTAssertTrue(points.waitUntilExists(timeout: 5))
        points.hover()
        frame("ai")
        points.click()
        XCTAssertTrue(element(AccessibilityID.aiResultPasteButton).waitUntilExists(timeout: 10))
        frame("result")
    }
}
