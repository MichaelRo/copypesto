// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftData
import Testing
@testable import Pesto

@Suite("Clip titles on Mac cards in All vs collections")
@MainActor
struct ClipboardCardTitlesTests {
    private func makeItem(
        type: ClipboardType,
        preview: String,
        sourceAppName: String = "Safari",
        customTitle: String? = nil,
        ogTitle: String? = nil,
        ogSiteName: String? = nil
    ) throws
    -> ClipboardItem {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let item = ClipboardItem(
            type: type,
            sourceAppName: sourceAppName,
            previewText: preview,
            contentHash: UUID().uuidString,
            byteSize: preview.utf8.count,
            deviceID: "test-device",
            sequenceNumber: 1
        )
        item.customTitle = customTitle
        item.ogTitle = ogTitle
        item.ogSiteName = ogSiteName
        context.insert(item)
        return item
    }

    @Test("in All, a link with both titles shows the person's title as a kicker above its page title")
    func whenInAllLinkHasOGAndCustomTitle_thenKickerAndPageTitle() throws {
        let item = try makeItem(
            type: .url,
            preview: "https://developer.apple.com/documentation/swiftui/view",
            customTitle: "SwiftUI View Docs",
            ogTitle: "View | Apple Developer Documentation",
            ogSiteName: "Apple Developer"
        )
        let card = ClipboardCard(item: item, inCollection: false)

        #expect(card.trimmedCustomTitle == "SwiftUI View Docs")
        #expect(card.faceLinkTitle == "View | Apple Developer Documentation")
        #expect(card.showsTitleOnCardFace)
        #expect(card.showsTopTitleKicker)
        let lines = CardMetaLine.candidates(card.metaFacts)
        #expect(lines.first?.hasPrefix("Safari") == true)
        #expect(lines.allSatisfy { !$0.contains("SwiftUI View Docs") })
    }

    @Test("in a collection a link draws the same two titles")
    func whenInCollectionLinkHasOGAndCustomTitle_thenKickerAndPageTitle() throws {
        let item = try makeItem(
            type: .url,
            preview: "https://developer.apple.com/documentation/swiftui/view",
            customTitle: "SwiftUI View Docs",
            ogTitle: "View | Apple Developer Documentation",
            ogSiteName: "Apple Developer"
        )
        let card = ClipboardCard(item: item, inCollection: true)

        #expect(card.faceLinkTitle == "View | Apple Developer Documentation")
        #expect(card.showsTopTitleKicker)
        let lines = CardMetaLine.candidates(card.metaFacts)
        #expect(lines.first?.hasPrefix("Safari") == true)
        #expect(lines.allSatisfy { !$0.contains("SwiftUI View Docs") })
    }

    @Test("a link with a page title only draws no kicker and still draws the page title")
    func whenLinkHasOGTitleOnly_thenPageTitleWithoutKicker() throws {
        let item = try makeItem(
            type: .url,
            preview: "https://developer.apple.com/documentation/swiftui/view",
            customTitle: nil,
            ogTitle: "View | Apple Developer Documentation"
        )
        let card = ClipboardCard(item: item, previewsAllowed: false, inCollection: true)

        #expect(card.faceLinkTitle == "View | Apple Developer Documentation")
        #expect(card.usesRichURLBody)
        #expect(!card.showsTitleOnCardFace)
        #expect(!card.showsTopTitleKicker)
    }

    @Test("a link with only the person's title shows its kicker even when previews are off")
    func whenLinkHasCustomTitleOnly_thenShowsTopTitleKicker() throws {
        let item = try makeItem(
            type: .url,
            preview: "https://developer.apple.com/documentation/swiftui/view",
            customTitle: "SwiftUI View Docs"
        )
        let card = ClipboardCard(item: item, previewsAllowed: false, inCollection: true)

        #expect(card.showsTitleOnCardFace)
        #expect(card.showsTopTitleKicker)
        #expect(card.faceLinkTitle == nil)
    }

    @Test("a full-bleed link card has no title chip of its own, the title is drawn on its gradient")
    func whenFullBleedLinkCard_thenNoDuplicateChipTitle() throws {
        let titled = try makeItem(
            type: .url,
            preview: "https://developer.apple.com/documentation/swiftui/view",
            customTitle: "SwiftUI View Docs",
            ogTitle: "View | Apple Developer Documentation"
        )
        #expect(ClipboardCard(item: titled, inCollection: true).fullBleedLinkChromeTitle == nil)
        #expect(ClipboardCard(item: titled, inCollection: false).fullBleedLinkChromeTitle == nil)
    }

    @Test("the title stays out of the rich link's rename slot while it is edited, and the foot line stays the same")
    func whenRenaming_thenFootLineDoesNotChange() throws {
        let item = try makeItem(
            type: .url, preview: "https://example.com/a", customTitle: "Mine", ogTitle: "Page"
        )
        let resting = ClipboardCard(item: item)
        let renaming = ClipboardCard(item: item, isRenamingTitle: true)
        #expect(CardMetaLine.candidates(renaming.metaFacts) == CardMetaLine.candidates(resting.metaFacts))
        #expect(renaming.showsTitleOnCardFace == resting.showsTitleOnCardFace)
        #expect(renaming.hasTopTitleSlot && resting.hasTopTitleSlot)
    }

    @Test("a color card keeps its full-bleed layout while its title is renamed, as a picture and a picture link do")
    func whenRenamingAMediaCard_thenItKeepsItsLayout() throws {
        let item = try makeItem(type: .color, preview: "#3F7D4E", customTitle: "Basil")
        let resting = ClipboardCard(item: item)
        let renaming = ClipboardCard(item: item, isRenamingTitle: true)
        guard case .fullBleedColor = resting.treatment else {
            Issue.record("a color card is full-bleed at rest: \(resting.treatment)")
            return
        }
        #expect(renaming.treatment == resting.treatment)
    }

    @Test("a screen-share cover hides the page title of a link, a content-filter blur keeps the person's title")
    func whenConcealedInCollection_thenPageTitleHiddenAndPersonTitleFollowsTheCover() throws {
        let item = try makeItem(
            type: .url,
            preview: "https://internal.example.com/secret",
            customTitle: "Internal Token",
            ogTitle: "Secret Page"
        )
        let shared = ClipboardCard(item: item, isPrivacyBlurred: true, inCollection: true)
        #expect(shared.trimmedCustomTitle == nil)
        #expect(shared.faceLinkTitle == nil)
        #expect(!shared.showsTitleOnCardFace)

        item.isNSFW = true
        let filtered = ClipboardCard(item: item, inCollection: true)
        #expect(filtered.isBlurredAsSensitive)
        #expect(filtered.trimmedCustomTitle == "Internal Token")
        #expect(filtered.faceLinkTitle == nil)
    }

    private enum Kind: CaseIterable { case text, richLink, picture, color, secret }
    private enum Cover: CaseIterable { case none, screenShare, contentFilter }

    private func card(_ kind: Kind, _ cover: Cover) throws -> ClipboardCard {
        let item = switch kind {
        case .text: try makeItem(type: .text, preview: "Meeting at 3pm", customTitle: "Mine")
        case .richLink: try makeItem(
                type: .url, preview: "https://example.com/a", customTitle: "Mine", ogTitle: "Page"
            )
        case .picture: try makeItem(type: .image, preview: "", customTitle: "Mine")
        case .color: try makeItem(type: .color, preview: "#2F7A49", customTitle: "Mine")
        case .secret: try makeItem(type: .text, preview: "4111 1111 1111 1111", customTitle: "Mine")
        }
        if kind == .secret { item.sensitivityRaw = SensitivityCategory.creditCard.rawValue }
        item.isNSFW = cover == .contentFilter
        return ClipboardCard(item: item, isPrivacyBlurred: cover == .screenShare)
    }

    @Test(
        "every kind of card shows the title on its face, never in the foot, and none under the screen-share cover"
    )
    func whenAnyKindAnyCover_thenTitleIsOnTheFaceOrNowhere() throws {
        for kind in Kind.allCases {
            for cover in Cover.allCases {
                let card = try card(kind, cover)
                let onFace = card.showsTitleOnCardFace
                let inFoot = CardMetaLine.candidates(card.metaFacts).contains { $0.contains("Mine") }
                #expect(onFace == (cover != .screenShare), "\(kind) \(cover)")
                #expect(!inFoot, "\(kind) \(cover): the title never sits in the foot line")
            }
        }
    }

    @Test("a hidden secret keeps the title and hides the value, and its foot line is the app, the age and Secret")
    func whenSecretHidden_thenTitleOnFaceAndFootIsAppAndAge() throws {
        let secret = try card(.secret, .none)
        #expect(secret.concealment.isConcealed)
        #expect(secret.showsTitleOnCardFace)
        #expect(secret.showsTopTitleKicker)
        #expect(CardMetaLine.candidates(secret.metaFacts).first?.hasPrefix("Safari") == true)
    }
}
