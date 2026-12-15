// SPDX-License-Identifier: MIT
import AppKit
import XCTest

final class URLCardMenuUITests: PestoUITestCase {
    func test_whenRightClickingURLCard_thenCopyPageTitleAndPreviewImageSitUnderCopy() {
        launch(
            defaults: ["hasOnboarded": "true", "linkPreviewsEnabled": "true"],
            linkStubMillis: 10
        )
        showOverlay()
        copyToClipboard("https://example.com/article")

        let urlCard = waitForCapture(containing: "example.com/article", timeout: 10)
        // Wait for the 10 ms link preview stub to populate ogTitle ("Stub page <seed>") in value before right-clicking.
        XCTAssertTrue(
            waitForCondition(timeout: 5) { ((urlCard.value as? String) ?? "").contains("Stub page") },
            "Link preview stub did not populate page title before opening context menu"
        )

        urlCard.rightClick()

        let copyItem = app.menuItems["Copy"]
        XCTAssertTrue(copyItem.waitUntilExists(timeout: 5), "Copy menu item missing")
        let copyAsMenu = app.menuItems["Copy As\u{2026}"]
        XCTAssertTrue(copyAsMenu.waitUntilExists(timeout: 5), "Copy As submenu missing")
        copyAsMenu.hover()

        let copyTitleItem = app.menuItems["Page Title"]
        let copyImageItem = app.menuItems["Preview Image"]
        XCTAssertTrue(copyTitleItem.waitUntilExists(timeout: 5), "Page Title missing")
        XCTAssertTrue(copyImageItem.waitUntilExists(timeout: 5), "Preview Image missing")

        copyTitleItem.click()
        let board = NSPasteboard(name: NSPasteboard.Name("io.pesto.uitest.\(session)"))
        XCTAssertTrue(
            waitForCondition(timeout: 5) {
                guard let text = board.string(forType: .string) else { return false }
                return !text.isEmpty && !text.contains("https://")
            },
            "Copy As -> Page Title should write the page title to the pasteboard"
        )

        urlCard.rightClick()
        XCTAssertTrue(copyAsMenu.waitUntilExists(timeout: 5))
        copyAsMenu.hover()
        XCTAssertTrue(copyImageItem.waitUntilExists(timeout: 5))
        copyImageItem.click()
        XCTAssertTrue(
            waitForCondition(timeout: 5) {
                board.data(forType: .png) != nil || board.data(forType: .tiff) != nil
            },
            "Copy As -> Preview Image should write image data to the pasteboard"
        )
    }
}
