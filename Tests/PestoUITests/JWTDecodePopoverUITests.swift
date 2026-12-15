// SPDX-License-Identifier: MIT
import XCTest

final class JWTDecodePopoverUITests: PestoUITestCase {
    func test_whenJWTCardUsesDecodeJWT_thenPopoverOpensAndCopyPayloadWorks() {
        launch(
            seed: "empty",
            defaults: ["hasOnboarded": "true", "uitestAuthenticationGranted": "true"],
            extraEnvironment: ["PESTO_UITEST_REAL_PASTE": "1"]
        )
        let jwt = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9."
            + "eyJzdWIiOiJwZXN0byIsIm5hbWUiOiJBZGEgTG92ZWxhY2UifQ.c2lnbmF0dXJlLWJ5dGVz"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(jwt, forType: .string)
        showOverlay()

        let token = cards.matching(NSPredicate(format: "label CONTAINS[c] 'token'")).firstMatch
        XCTAssertTrue(token.waitUntilExists(timeout: 15), "JWT token card appears from pasteboard")
        token.rightClick()

        let decode = app.menuItems["Decode JWT"].firstMatch
        XCTAssertTrue(decode.waitUntilExists(timeout: 5), "JWT card offers Decode JWT")
        decode.click()

        let copyPayload = element(AccessibilityID.decodeJWTCopyPayload)
        XCTAssertTrue(copyPayload.waitUntilExists(timeout: 5), "Decoded JWT popover opens with Copy Payload")
        XCTAssertTrue(overlay.staticTexts["Decoded JWT"].exists)
        capture("jwt-decode-popover")
        copyPayload.click()

        XCTAssertTrue(
            waitForCondition(timeout: 5) {
                NSPasteboard.general.string(forType: .string)?.contains("Ada Lovelace") == true
            },
            "Copy Payload writes decoded JSON to the pasteboard"
        )
    }
}
