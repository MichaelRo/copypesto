// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Showing the real content of a hidden clip")
struct HiddenClipRevealTests {
    @Test("an ordinary clip needs no authentication")
    func whenNotHidden_thenPermitted() async {
        let refusing = StubUserAuthenticator(available: true, grants: false)
        #expect(await HiddenClipReveal.permitted(
            isHidden: false,
            using: refusing,
            reason: "x",
            grace: AuthenticationGrace()
        ))
    }

    @Test("a hidden clip is shown only after Touch ID or the account password")
    func whenHidden_thenNeedsAuthentication() async {
        #expect(await HiddenClipReveal.permitted(
            isHidden: true, using: StubUserAuthenticator(available: true, grants: true), reason: "x",
            grace: AuthenticationGrace()
        ))
        #expect(await !HiddenClipReveal.permitted(
            isHidden: true, using: StubUserAuthenticator(available: true, grants: false), reason: "x",
            grace: AuthenticationGrace()
        ))
    }

    @Test("a Mac that cannot authenticate at all cannot show a hidden clip: it fails closed")
    func whenNothingCanAuthenticate_thenRefused() async {
        #expect(await !HiddenClipReveal.permitted(
            isHidden: true, using: StubUserAuthenticator(available: false, grants: false), reason: "x",
            grace: AuthenticationGrace()
        ))
    }

    @Test("a revealed clip shows the start of its text, and nothing when the payload is not text")
    func readableText_isTheStartOfTheText() {
        #expect(HiddenClipReveal.readableText(from: Data("4242 4242 4242 4242".utf8)) == "4242 4242 4242 4242")
        #expect(HiddenClipReveal.readableText(from: Data(String(repeating: "a", count: 900).utf8))?.count == 500)
        #expect(HiddenClipReveal.readableText(from: Data([0xFF, 0xFE, 0x00])) == nil)
        #expect(HiddenClipReveal.readableText(from: nil) == nil)
    }

    @Test("a hidden picture reveals as a picture, never as text read from its bytes")
    func whenHiddenClipIsPicture_thenRevealIsPicture() {
        let bytes = Data([0x89, 0x50, 0x4E, 0x47])
        #expect(HiddenClipReveal.revealed(type: .image, payload: bytes) == .picture)
        #expect(HiddenClipReveal.revealed(type: .image, payload: Data("4242 4242 4242 4242".utf8)) == .picture)
        #expect(HiddenClipReveal.revealed(type: .image, payload: nil) == nil)
    }

    @Test("a hidden text reveals as the start of its text")
    func whenHiddenClipIsText_thenRevealIsText() {
        #expect(HiddenClipReveal.revealed(type: .text, payload: Data("sk_live_abc".utf8)) == .text("sk_live_abc"))
        #expect(HiddenClipReveal.revealed(type: .text, payload: Data([0xFF, 0xFE])) == nil)
    }

    @Test("Show on a hidden picture never opens the picture's bytes: the card draws it from the store")
    func whenHiddenClipIsAStoredPicture_thenRevealDoesNotDecryptIt() {
        let item = ClipboardItem(
            type: .image, sourceAppName: "Preview", previewText: "", contentHash: "picture",
            byteSize: 20_000_000, deviceID: "test-device", sequenceNumber: 1
        )
        #expect(HiddenClipReveal.revealed(item) == nil)
        item.blob = ClipboardBlob(
            encryptedData: Data("not a ciphertext".utf8),
            nonceData: Data(count: 12),
            mimeType: "image/png"
        )
        #expect(HiddenClipReveal.revealed(item) == .picture)
    }
}
