// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("A person's title and a link's page title (ADR 0094)")
struct CardTitlesTests {
    @Test("a link with both titles shows the person's title as the kicker and keeps the page title")
    func whenLinkHasBoth_thenKickerAndPageTitle() {
        let titles = CardTitles.link(custom: "SwiftUI View Docs", og: "View | Apple Developer", concealed: false)
        #expect(titles.kicker == "SwiftUI View Docs")
        #expect(titles.pageTitle == "View | Apple Developer")
    }

    @Test("a link with only a page title has no kicker, and one with only the person's title has no page title")
    func whenLinkHasOne_thenTheOtherIsNil() {
        let page = CardTitles.link(custom: nil, og: "Page", concealed: false)
        #expect(page.kicker == nil && page.pageTitle == "Page")
        let person = CardTitles.link(custom: "Mine", og: nil, concealed: false)
        #expect(person.kicker == "Mine" && person.pageTitle == nil)
    }

    @Test("blank titles count as none and the others are trimmed")
    func whenBlank_thenNil() {
        let titles = CardTitles.link(custom: "   ", og: "\n", concealed: false)
        #expect(titles.kicker == nil && titles.pageTitle == nil)
        let padded = CardTitles.link(custom: "  Mine ", og: " Page\n", concealed: false)
        #expect(padded.kicker == "Mine" && padded.pageTitle == "Page")
    }

    @Test("a concealed link hides the page title, which is the page's content, and keeps the person's own title")
    func whenConcealed_thenOnlyThePageTitleGoes() {
        let titles = CardTitles.link(custom: "Internal token", og: "Secret page", concealed: true)
        #expect(titles.kicker == "Internal token")
        #expect(titles.pageTitle == nil)
    }

    @Test("the person's title shows on every card except under the screen-share cover and Hide Clip Contents")
    func whenCovered_thenOnlyTheShareCoverHidesThePersonTitle() {
        let cases: [(CardConcealment, String?)] = [
            (
                CardConcealment(screenShareBlur: false, nsfwBlurred: false, maskedSecret: false, secretShown: false),
                "Mine"
            ),
            (
                CardConcealment(screenShareBlur: false, nsfwBlurred: true, maskedSecret: false, secretShown: false),
                "Mine"
            ),
            (
                CardConcealment(screenShareBlur: false, nsfwBlurred: false, maskedSecret: true, secretShown: false),
                "Mine"
            ),
            (
                CardConcealment(screenShareBlur: false, nsfwBlurred: false, maskedSecret: true, secretShown: true),
                "Mine"
            ),
            (
                CardConcealment(
                    screenShareBlur: false, nsfwBlurred: false, maskedSecret: false, secretShown: false,
                    pendingAnalysis: true
                ), "Mine"
            ),
            (CardConcealment(screenShareBlur: true, nsfwBlurred: false, maskedSecret: false, secretShown: false), nil),
            (CardConcealment(screenShareBlur: true, nsfwBlurred: false, maskedSecret: true, secretShown: false), nil),
            (CardConcealment(screenShareBlur: true, sensitiveBlur: false), nil),
            (CardConcealment(screenShareBlur: false, sensitiveBlur: true), "Mine")
        ]
        for (concealment, expected) in cases {
            #expect(concealment.showsPersonTitle == (expected != nil))
            #expect(CardTitles.person("  Mine ", concealment: concealment) == expected)
        }
    }

    @Test("a blank title is no title even where titles show")
    func whenBlankPersonTitle_thenNil() {
        let open = CardConcealment(screenShareBlur: false, sensitiveBlur: false)
        #expect(CardTitles.person("  ", concealment: open) == nil)
        #expect(CardTitles.person(nil, concealment: open) == nil)
    }
}
