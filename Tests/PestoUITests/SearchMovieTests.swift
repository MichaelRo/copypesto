// SPDX-License-Identifier: MIT
import XCTest

@MainActor
final class SearchMovieTests: PestoUITestCase {
    func test_whenSearchingForGate_thenOnlyTheBoardingPassRemains() {
        let recording = ProcessInfo.processInfo.environment["PESTO_SEARCH_MOVIE"] == "1"
        launch(
            seed: "lunchRush",
            defaults: [
                "hasOnboarded": "true", "cardSize": "large", "accentColorHex": "brand",
                "linkPreviewsEnabled": "false", "appearanceMode": movieAppearance
            ],
            backdrop: "plain", motion: true
        )
        let backdrop = element("marketing-backdrop")
        XCTAssertTrue(backdrop.waitUntilExists(timeout: 10))
        for clip in ["Train to Genoa", "#2F7A49", "Lands 6:40 pm"] {
            copyToClipboard(clip)
            Thread.sleep(forTimeInterval: 0.7)
        }
        showOverlay()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(card(containing: "Train to Genoa").exists)
        let bounds = backdrop.frame
        let rect = CGRect(x: bounds.minX, y: bounds.maxY - 366, width: 652, height: 366)
        XCTAssertTrue(bounds.contains(rect))
        let region = [rect.minX, rect.minY, rect.width, rect.height].map { String(Int($0)) }.joined(separator: ",")
        if recording {
            XCTContext.runActivity(named: "Recording region \(region)") { _ in }
            Thread.sleep(forTimeInterval: 2)
        }
        element(AccessibilityID.searchButton).click()
        XCTAssertTrue(element(AccessibilityID.searchField).waitUntilExists(timeout: 5))
        parkPointer()
        for letter in "gate" {
            Thread.sleep(forTimeInterval: 0.35)
            overlay.typeText(String(letter))
        }
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(cards.count, 1, cards.allElementsBoundByIndex.map(\.label).description)
        XCTAssertTrue(rect.contains(cards.firstMatch.frame), cards.firstMatch.frame.debugDescription)
        XCTAssertTrue(cards.firstMatch.label.contains("GATE B7"))
        if recording { Thread.sleep(forTimeInterval: 2.1) }
        overlay.typeKey(.escape, modifierFlags: [])
        if recording { Thread.sleep(forTimeInterval: 4) }
    }
}
