// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("Content filter notice")
struct ContentFilterNoticeTests {
    @Test("with picture screening available, the note says pictures are screened, best-effort")
    func whenAvailable_thenMentionsScreening() {
        let text = ContentFilterNotice.text(pictureScreeningAvailable: true)
        #expect(text.contains("on-device model"))
        #expect(text.contains("best-effort"))
        #expect(text.contains("Mark as Sensitive"))
    }

    @Test("without Apple Intelligence, the note explains what Strict does with pictures")
    func whenUnavailable_thenExplainsStrictPictureAdmission() {
        let text = ContentFilterNotice.text(pictureScreeningAvailable: false)
        #expect(text.contains("Strict skips new pictures and GIFs"))
        #expect(text.contains("Apple Intelligence"))
        #expect(text.contains("Mark as Sensitive"))
        #expect(!text.contains("are screened by"))
    }

    @Test("both notes explain all four choices and when link previews contact sites")
    func whenEitherState_thenModesExplained() {
        for available in [true, false] {
            let text = ContentFilterNotice.text(pictureScreeningAvailable: available)
            #expect(text.contains("Blur") && text.contains("Hide") && text.contains("Show"))
            #expect(text.contains("Strict skips flagged links"))
            #expect(text.contains("Link Previews contacts the linked site"))
        }
    }
}
