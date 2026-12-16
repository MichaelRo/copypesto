// SPDX-License-Identifier: MIT
import XCTest

/// The usage suggestions of ADR 0125 in the real shelf capsule: what it says, its buttons, and that an answer is final.
/// The screenshots (`usage-suggestion-*`) are the visual check for the capsule's one line.
final class UsageSuggestionUITests: PestoUITestCase {
    private var banner: XCUIElement {
        element(AccessibilityID.shelfSuggestionBanner)
    }

    /// Counts on three days ending today, in `UsageEvidence`'s stored shape.
    private func evidence(_ kind: String, perDay: Int) -> String {
        let calendar = Calendar.current
        let origin = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
        let today = calendar.dateComponents([.day], from: origin, to: calendar.startOfDay(for: .now)).day ?? 0
        let days = (0..<3).map { #"{"day":\#(today - $0),"count":\#(perDay)}"# }.joined(separator: ",")
        return #"{"counts":{"\#(kind)":[\#(days)]},"seen":[]}"#
    }

    private func launchShelf(evidence: String) {
        let armed = Int(Date.now.addingTimeInterval(-10 * 86_400).timeIntervalSince1970)
        launch(defaults: [
            "hasOnboarded": "true", "shelfSuggestionsArmedAt": String(armed), "usageEvidence": evidence
        ])
        showOverlay()
    }

    private func closeShelf() {
        send(.hideOverlay)
        waitForNonExistence(overlay, timeout: 10, "the shelf did not close")
    }

    func test_whenCopiesWereSkippedOnAnOldMac_thenKeepThemTurnsThemOnOnce() {
        launchShelf(evidence: evidence("remoteCopySkipped", perDay: 2))
        XCTAssertTrue(banner.waitUntilExists(timeout: 10), "no usage suggestion on a Mac that skipped copies")
        XCTAssertTrue(
            banner.label.contains("Pesto skipped 6 copies from your other devices. Keep them?"),
            "the capsule said: \(banner.label)"
        )
        capture("usage-suggestion-keep-remote-copies", of: overlay)

        let keep = element(AccessibilityID.shelfSuggestionAcceptButton)
        XCTAssertEqual(keep.label, "Keep Them")
        keep.click()
        let undo = element(AccessibilityID.shelfSuggestionAcceptButton)
        XCTAssertTrue(undo.waitUntilExists(timeout: 5))
        XCTAssertEqual(undo.label, "Undo", "Keep Them should leave an Undo in the capsule")
        XCTAssertTrue(banner.label.contains("Pesto keeps copies from your other devices now."), banner.label)
        capture("usage-suggestion-kept", of: overlay)
        waitForNonExistence(banner, timeout: 12, "the confirmation should leave by itself")

        closeShelf()
        showOverlay()
        XCTAssertFalse(banner.waitUntilExists(timeout: 4), "an answered usage suggestion came back")
    }

    func test_whenPlainTextIsPastedFromTheShelf_thenTheTipNamesTheShortcutAndOnlyGotIt() {
        launchShelf(evidence: evidence("plainTextShelfPaste", perDay: 2))
        XCTAssertTrue(banner.waitUntilExists(timeout: 10), "no plain-text tip")
        XCTAssertTrue(banner.label.contains("⌃⌥⌘V does it from any app."), "the capsule said: \(banner.label)")
        XCTAssertEqual(element(AccessibilityID.shelfSuggestionAcceptButton).label, "Got It")
        XCTAssertFalse(
            element(AccessibilityID.shelfSuggestionDeclineButton).exists, "a tip has nothing to decline"
        )
        capture("usage-suggestion-plain-text-tip", of: overlay)
        element(AccessibilityID.shelfSuggestionAcceptButton).click()
        waitForNonExistence(banner, timeout: 5, "Got It should close the capsule")
    }

    func test_whenTheShelfIsOpenedFromTheMenuBar_thenNoThanksIsFinal() {
        launchShelf(evidence: evidence("shelfOpenedFromMenuBar", perDay: 2))
        XCTAssertTrue(banner.waitUntilExists(timeout: 10), "no shelf-shortcut suggestion")
        capture("usage-suggestion-shelf-shortcut", of: overlay)
        element(AccessibilityID.shelfSuggestionDeclineButton).click()
        waitForNonExistence(banner, timeout: 5, "No Thanks should close the capsule")
        closeShelf()
        showOverlay()
        XCTAssertFalse(banner.waitUntilExists(timeout: 4), "a declined usage suggestion came back")
    }
}
