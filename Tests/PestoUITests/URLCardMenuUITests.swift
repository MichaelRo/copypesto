// SPDX-License-Identifier: MIT
import AppKit
import XCTest

final class URLCardMenuUITests: PestoUITestCase {
    func test_whenRightClickingURLCard_thenCopyPageTitleAndPreviewImageSitUnderCopy() {
        launch(
            defaults: ["hasOnboarded": "true", "linkPreviewsEnabled": "true"],
            linkStubMillis: 10
        )
        let board = NSPasteboard(name: NSPasteboard.Name("io.pesto.uitest.\(session)"))
        board.clearContents()
        board.setString("https://example.com/article", forType: .string)
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))

        showOverlay()

        let urlCard = card(containing: "example.com/article")
        XCTAssertTrue(urlCard.waitUntilExists(timeout: 10), "URL card missing")
        // Allow the 10 ms link preview stub to populate ogTitle and persist ogImageData
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))

        // Reopen overlay so LinkPreviewImageStore-backed urlOGImage is loaded into the card's context menu
        overlay.typeKey(.escape, modifierFlags: [])
        showOverlay()
        let refreshedCard = card(containing: "example.com/article")
        XCTAssertTrue(refreshedCard.waitUntilExists(timeout: 10), "refreshed URL card missing")
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))

        refreshedCard.rightClick()

        let copyItem = app.menuItems["Copy"]
        XCTAssertTrue(copyItem.waitUntilExists(timeout: 5), "Copy menu item missing")
        let linkPreviewMenu = app.menuItems["Link Preview"]
        XCTAssertTrue(linkPreviewMenu.waitUntilExists(timeout: 5), "Link Preview submenu missing")
        linkPreviewMenu.hover()

        let copyTitleItem = app.menuItems["Copy Page Title"]
        let copyImageItem = app.menuItems["Copy Preview Image"]
        XCTAssertTrue(copyTitleItem.waitUntilExists(timeout: 5), "Copy Page Title missing")
        XCTAssertTrue(copyImageItem.waitUntilExists(timeout: 5), "Copy Preview Image missing")
    }
}
