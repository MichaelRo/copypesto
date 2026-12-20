// SPDX-License-Identifier: MIT
import XCTest

extension AccessibilityAuditTests {
    func test_hardSecretConfirmation_passesTheAccessibilityAudit() throws {
        launch(seed: "secretPicture", defaults: [
            "hasOnboarded": "true",
            "appearanceMode": "light",
            "uitestAuthenticationGranted": "true"
        ])
        showOverlay()
        let covered = card(containing: "4242")
        XCTAssertTrue(covered.waitUntilExists(timeout: 30))
        covered.rightClick()
        chooseMenuItem("Privacy", "Not a Secret")
        XCTAssertTrue(element(AccessibilityID.hardSecretConfirmButton).waitUntilExists(timeout: 5))
        try auditInBothAppearances("hard secret confirmation", knownFindings: [
            KnownAuditFinding(.parentChild, "Parent/Child mismatch", on: nil, allowed: 2)
        ])
    }
}
