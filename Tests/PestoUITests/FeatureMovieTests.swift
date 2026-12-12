// SPDX-License-Identifier: MIT
import AppKit
import XCTest

@MainActor
final class FeatureMovieTests: PestoUITestCase {
    private let recording = ProcessInfo.processInfo.environment["PESTO_FEATURE_MOVIE"] == "1"

    private func start(seed: String) {
        launch(
            seed: seed,
            defaults: [
                "hasOnboarded": "true", "cardSize": "large", "accentColorHex": "brand",
                "linkPreviewsEnabled": "false", "appearanceMode": movieAppearance
            ],
            backdrop: "plain", motion: recording
        )
        XCTAssertTrue(element("marketing-backdrop").waitUntilExists(timeout: 10))
    }

    private func hold(_ seconds: TimeInterval) {
        if recording { Thread.sleep(forTimeInterval: seconds) }
    }

    private func record() {
        let backdrop = element("marketing-backdrop").frame.integral
        let region = [backdrop.minX, backdrop.minY, backdrop.width, backdrop.height]
            .map { String(Int($0)) }.joined(separator: ",")
        XCTContext.runActivity(named: "Recording region \(region)") { _ in }
        hold(2)
    }

    func test_whenThreeClipsBecomeAStack_thenEachClipIsMadeReadyInOrder() throws {
        start(seed: "lunchRush")
        try "com.apple.Notes".write(
            to: workDirectory.appendingPathComponent("copy-source"), atomically: true, encoding: .utf8
        )
        let clips = ["2 cups fresh basil", "1 cup grated parmesan", "½ cup toasted pine nuts"]
        for clip in clips.reversed() {
            copyToClipboard(clip)
            Thread.sleep(forTimeInterval: 0.5)
        }
        showOverlay()
        XCTAssertEqual(
            cards.allElementsBoundByIndex.prefix(clips.count).map(\.label),
            clips.map { "text from Notes: \($0)" }
        )
        hold(0.7)
        record()
        for index in clips.indices {
            if index > 0 { overlay.typeKey(.rightArrow, modifierFlags: []) }
            overlay.typeKey(.space, modifierFlags: [])
            hold(0.45)
        }
        element(AccessibilityID.pasteOneByOneButton).click()
        XCTAssertEqual(waitForPaste(count: 1), [clips[0]])
        XCTAssertTrue(app.staticTexts["Pasting 2/3"].waitUntilExists(timeout: 5))
        waitForStackClip(clips[1])
        hold(1.2)
        send(.stackUserPaste)
        XCTAssertTrue(app.staticTexts["Pasting 3/3"].waitUntilExists(timeout: 5))
        waitForStackClip(clips[2])
        hold(1.2)
        send(.stackUserPaste)
        XCTAssertTrue(app.staticTexts["All pasted"].waitUntilExists(timeout: 5))
        hold(5)
    }

    private func waitForStackClip(_ expected: String) {
        let board = NSPasteboard(name: NSPasteboard.Name("io.pesto.uitest.\(session)"))
        let ready = NSPredicate { _, _ in board.string(forType: .string) == expected }
        let expectation = XCTNSPredicateExpectation(predicate: ready, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
    }

    func test_whenOrderReplyFieldsAreFilled_thenTheRenderedReplyIsPasted() throws {
        start(seed: "lunchRush")
        showOverlay()
        element(AccessibilityID.searchButton).click()
        XCTAssertTrue(element(AccessibilityID.searchField).waitUntilExists(timeout: 5))
        overlay.typeText("order reply")
        let snippet = cards.matching(NSPredicate(format: "value CONTAINS %@", "named Order reply")).firstMatch
        XCTAssertTrue(snippet.waitUntilExists(timeout: 5))
        parkPointer()
        hold(0.7)
        record()
        snippet.doubleClick()
        let paste = element(AccessibilityID.fillInPasteButton)
        XCTAssertTrue(paste.waitUntilExists(timeout: 5))
        let fields = app.textFields
        let name = fields["Name"].firstMatch
        let jars = fields["Jars"].firstMatch
        XCTAssertTrue(name.exists, fields.debugDescription)
        XCTAssertTrue(jars.exists, fields.debugDescription)
        hold(0.5)
        name.click()
        name.typeText("Maya")
        hold(0.65)
        jars.click()
        jars.typeText("6")
        hold(1.5)
        paste.click()
        let rendered = try XCTUnwrap(waitForPaste(count: 1).first)
        XCTAssertEqual(rendered, "Thanks Maya, your order of 6 jars ships Thursday.")
        hold(5)
    }
}
