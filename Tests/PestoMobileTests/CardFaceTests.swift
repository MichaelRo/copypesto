// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import PestoCore
@testable import PestoMobile

@Suite("Which face a clip's card takes")
struct CardFaceTests {
    private func face(
        _ type: ClipboardType, _ text: String = "", aspect: Double? = nil, animated: Bool = false,
        linkPicture: Bool = false, concealed: Bool = false, secret: Bool = false
    )
    -> CardFace {
        CardFace.decide(.init(
            type: type, text: text, isConcealed: concealed, isSecret: secret, pictureAspect: aspect,
            isAnimated: animated, hasLinkPicture: linkPicture
        ))
    }

    @Test("a covered clip shows nothing of itself, whatever its kind, and says whether it is a secret")
    func whenConcealed_thenCovered() {
        #expect(face(.text, "ghp_secret", concealed: true, secret: true) == .covered(isSecret: true))
        #expect(face(.image, aspect: 1, concealed: true) == .covered(isSecret: false))
        #expect(face(.color, "#3F7D4E", concealed: true) == .covered(isSecret: false))
    }

    @Test("a secret after Show is its own face, never a large-text or link card of the mask")
    func whenASecretIsShown_thenItKeepsTheSecretFace() {
        #expect(face(.text, "•••• 4242", secret: true) == .shownSecret)
    }

    @Test("a secret picture after Show is its own face, drawn from the stored picture")
    func whenASecretPictureIsShown_thenItKeepsTheSecretPictureFace() {
        #expect(face(.image, aspect: 1, secret: true) == .shownSecretPicture)
        #expect(face(.image, aspect: 1, concealed: true, secret: true) == .covered(isSecret: true))
    }

    @Test("one emoji or symbol is a glyph card, with spaces around it too", arguments: ["🍝", " 🍝\n", "👩🏽‍🍳", "€"])
    func whenTheTextIsOneGlyph_thenItFillsTheCard(text: String) {
        if case .glyph = face(.text, text) {
            return
        }
        Issue.record("Expected .glyph for \(text), got \(face(.text, text))")
    }

    @Test("a letter, two emoji cluster, or emoji with words routes cleanly")
    func whenThereIsMore_thenItRoutesBySpecimen() {
        if case .glyph = face(.text, "a") { Issue.record("single letter is not a glyph") }
        if case .glyph(.emoji(_, count: 2)) = face(.text, "🍝🍝") {
            // 2-emoji clusters are promoted to C1 emoji clusters.
        } else {
            Issue.record("Expected emoji cluster for 🍝🍝")
        }
        if case .glyph = face(.text, "🍝 night") { Issue.record("emoji with words is not a glyph") }
    }

    @Test("a picture fills the card only near the card's shape (ADR 0015)", arguments: [0.8, 1.0, 1.11, 1.35])
    func whenPictureIsNearTheCardsShape_thenItFills(aspect: Double) {
        #expect(face(.image, aspect: aspect) == .picture(.fill, isAnimated: false))
    }

    @Test("a wide, tall or unmeasured picture is shown whole", arguments: [0.5625, 0.79, 1.36, 1.5, 1.78, nil])
    func whenPictureIsFarFromTheCardsShape_thenItIsShownWhole(aspect: Double?) {
        #expect(face(.image, aspect: aspect) == .picture(.fit, isAnimated: false))
    }

    @Test("a GIF fills the card across portrait and 16:9 shapes and keeps its badge; extreme panoramas fit whole")
    func whenAnimated_thenTheFaceSaysSo() {
        #expect(face(.image, aspect: 1, animated: true) == .picture(.fill, isAnimated: true))
        #expect(face(.image, aspect: 1.78, animated: true) == .picture(.fill, isAnimated: true))
        #expect(face(.image, aspect: 0.5625, animated: true) == .picture(.fill, isAnimated: true))
        #expect(face(.image, aspect: 3, animated: true) == .picture(.fit, isAnimated: true))
    }

    @Test("a receipt fills from its top; a square screenshot and a small icon are shown whole (ADR 0015)")
    func whenReceiptCaptureOrIcon_thenThePlacementFollowsTheirKind() {
        #expect(face(.image, aspect: 0.3) == .picture(.fillFromTop, isAnimated: false))
        let capture = CardFace.decide(.init(
            type: .image, text: "", isConcealed: false, pictureAspect: 1, isScreenCapture: true
        ))
        #expect(capture == .picture(.fit, isAnimated: false))
        let icon = CardFace.decide(.init(
            type: .image, text: "", isConcealed: false, pictureAspect: 1,
            pixelSize: CGSize(width: 64, height: 64), cardSize: CGSize(width: 190, height: 171)
        ))
        #expect(icon == .picture(.fit, isAnimated: false))
    }

    @Test("a color fills its card, with the ink Core picks for contrast")
    func whenColor_thenTheCardIsTheColorWithReadableInk() {
        guard case let .color(_, darkInk) = face(.color, "#2F7A49") else {
            Issue.record("a color clip is a color card")
            return
        }
        #expect(darkInk == .white)
        guard case let .color(_, lightInk) = face(.color, "#F6EFD9") else {
            Issue.record("a color clip is a color card")
            return
        }
        #expect(lightInk == .black)
    }

    @Test("short text is set large in Core's two sizes; longer or multi-line text is body text")
    func whenText_thenCoreDecidesTheSize() {
        #expect(face(.text, "Gate B7") == .shortText(.headline(
            text: "Gate B7",
            points: 24,
            tracking: -0.4,
            isMonospaced: false
        )))
        #expect(
            face(.text, "Bring the basil and the pecorino")
                == .shortText(.headline(
                    text: "Bring the basil and the pecorino",
                    points: 18,
                    tracking: -0.2,
                    isMonospaced: false
                ))
        )
        #expect(
            face(.text, "first line\nsecond line")
                == .shortText(.twoLineNote(headline: "first line", subhead: "second line"))
        )
        #expect(face(.text, String(repeating: "long ", count: 20)) == .text)
    }

    @Test("a link leads with its host, unless it has a stored preview picture")
    func whenLink_thenHostFirstOrItsPicture() {
        let link = LinkDisplay(host: "copypesto.net", rest: "/guide/")
        #expect(face(.url, "https://copypesto.net/guide/") == .link(
            link,
            .breadcrumb(host: "copypesto.net", segments: ["guide"])
        ))
        #expect(face(.url, "https://copypesto.net/guide/", linkPicture: true) == .linkPicture)
    }

    @Test("code and files keep their own faces")
    func whenCodeOrFile_thenTheirOwnFaces() {
        if case .code = face(.code, "let pesto = blend(basil)") {
            // Valid code specimen
        } else {
            Issue.record("Expected .code specimen")
        }
        #expect(face(.file, "file:///Users/me/recipe.pdf") == .file)
    }

    @Test("every clip with a person's title shows it as the kicker")
    func whenWithCustomTitle_thenKickerOnFace() {
        for type in [ClipboardType.text, .code, .file, .color, .image, .url] {
            let titles = CardFace.faceTitles(
                type: type, isConcealed: false, showsPersonTitle: true,
                customTitle: "  My Title  ", ogTitle: "Page Title"
            )
            #expect(titles.kicker == "My Title")
            #expect(titles.pageTitle == (type == .url ? "Page Title" : nil))
            #expect(CardFace.showsCustomTitleOnFace(showsPersonTitle: true, customTitle: "My Title"))
        }
    }

    @Test("a link with a page title only has no kicker and shows the page title")
    func whenLinkWithPageTitleOnly_thenNoKicker() {
        let titles = CardFace.faceTitles(
            type: .url, isConcealed: false, showsPersonTitle: true,
            customTitle: nil, ogTitle: "  SwiftUI Overview  "
        )
        #expect(titles.kicker == nil)
        #expect(titles.pageTitle == "SwiftUI Overview")
        #expect(!CardFace.showsCustomTitleOnFace(showsPersonTitle: true, customTitle: nil))
    }

    @Test("a non-link clip ignores any page title and a blank title is none")
    func whenNonLinkOrBlankTitle_thenNil() {
        let titles = CardFace.faceTitles(
            type: .text, isConcealed: false, showsPersonTitle: true,
            customTitle: "   ", ogTitle: "Ignored"
        )
        #expect(titles.kicker == nil && titles.pageTitle == nil)
        #expect(!CardFace.showsCustomTitleOnFace(showsPersonTitle: true, customTitle: "   "))
    }

    @Test("a covered clip keeps its person's title and hides the page title; only the screen-share cover hides both")
    func whenCovered_thenOnlyTheShareCoverHidesThePersonTitle() {
        let covered = CardFace.faceTitles(
            type: .url, isConcealed: true, showsPersonTitle: true,
            customTitle: "Secret", ogTitle: "Hidden"
        )
        #expect(covered.kicker == "Secret" && covered.pageTitle == nil)
        let shared = CardFace.faceTitles(
            type: .url, isConcealed: true, showsPersonTitle: false,
            customTitle: "Secret", ogTitle: "Hidden"
        )
        #expect(shared.kicker == nil && shared.pageTitle == nil)
        #expect(!CardFace.showsCustomTitleOnFace(showsPersonTitle: false, customTitle: "Secret"))
    }

    @Test("a card title reduces the body height budget while keeping at least one line")
    func whenCardHasFaceTitle_thenBodyHeightAccountsForTitle() {
        let metrics = PestoMobile.CardMetrics(width: 179, typeSize: .large)
        #expect(metrics.bodyHeight(hasTitle: true) < metrics.bodyHeight(hasTitle: false))
        #expect(metrics.lines(.callout, hasTitle: true) <= metrics.lines(.callout, hasTitle: false))

        let huge = PestoMobile.CardMetrics(width: 179, typeSize: .accessibility5)
        #expect(huge.bodyHeight(hasTitle: true) >= 0)
        #expect(huge.lines(.callout, hasTitle: true) >= 1)
    }

    @MainActor
    private func renderFace(
        _ item: ClipboardItem,
        face: PestoMobile.CardFace,
        media: CardMediaState,
        inCollection: Bool
    )
    -> Data {
        let cardSize = CGSize(width: 179, height: CardGridLayout.cardHeight(forWidth: 179))
        let view = ClipCardFace(
            item: item,
            face: face,
            media: media,
            width: cardSize.width,
            revision: ClipCard.Revision(item),
            inCollection: inCollection
        )
        .frame(width: cardSize.width, height: cardSize.height)
        .background(Color.white)
        .environment(\.pestoSurface, .white)
        let host = UIHostingController(rootView: view)
        host.overrideUserInterfaceStyle = .light
        host.view.bounds = CGRect(origin: .zero, size: cardSize)
        host.view.layoutIfNeeded()
        return UIGraphicsImageRenderer(size: cardSize).pngData { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
    }

    @Test("a card whose tab and tint both show its mark draws no dot in its foot line; any other card draws it")
    @MainActor
    func whenTheDotStepsAside_thenTheFootLineDrawsNoMark() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let item = ClipboardItem(
            type: .text, sourceAppName: "Notes", previewText: "Marked clip",
            contentHash: "dot", byteSize: 11, deviceID: "d", sequenceNumber: 1
        )
        context.insert(item)
        let unmarked = try await renderFaceInWindow(item, showsMarkDot: true)
        item.mark = .red
        #expect(item.mark == .red)
        let withDot = try await renderFaceInWindow(item, showsMarkDot: true)
        let withoutDot = try await renderFaceInWindow(item, showsMarkDot: false)
        #expect(withDot != unmarked)
        #expect(withoutDot == unmarked)
    }

    /// Hosted in a real window of the app's scene: outside one, the face's foot line is never laid out.
    @MainActor
    private func renderFaceInWindow(_ item: ClipboardItem, showsMarkDot: Bool) async throws -> Data {
        let scene = try await HostedScene.scene()
        let size = CGSize(width: 179, height: CardGridLayout.cardHeight(forWidth: 179))
        let view = ClipCardFace(
            item: item, face: .text, media: CardMediaState(), width: size.width,
            revision: ClipCard.Revision(item), inCollection: false
        )
        .frame(width: size.width, height: size.height)
        .background(Color.white)
        .environment(\.pestoSurface, .white)
        .environment(\.cardClock, Date(timeIntervalSince1970: 1_800_000_000))
        .environment(\.cardShowsMarkDot, showsMarkDot)
        let host = UIHostingController(rootView: view)
        host.overrideUserInterfaceStyle = .light
        host.safeAreaRegions = []
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        for _ in 0..<5 {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        return UIGraphicsImageRenderer(size: size).pngData { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    @Test("rendering ClipCardFace in a collection draws titles across text, links, pictures, and colors")
    @MainActor
    func whenClipCardFaceRenderedInCollection_thenTitleAppearsAcrossAllKinds() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)

        let textItem = ClipboardItem(
            type: .text, sourceAppName: "Notes", previewText: "Body line one\nBody line two",
            contentHash: "h1", byteSize: 27, deviceID: "d", sequenceNumber: 1
        )
        textItem.customTitle = "Release notes"
        context.insert(textItem)
        let titledTextInAll = renderFace(textItem, face: .text, media: CardMediaState(), inCollection: false)
        let titledTextInCollection = renderFace(textItem, face: .text, media: CardMediaState(), inCollection: true)
        #expect(titledTextInAll == titledTextInCollection)
        textItem.customTitle = nil
        #expect(titledTextInAll != renderFace(textItem, face: .text, media: CardMediaState(), inCollection: false))

        let linkItem = ClipboardItem(
            type: .url, sourceAppName: "Safari", previewText: "https://developer.apple.com/documentation/swiftui",
            contentHash: "h2", byteSize: 50, deviceID: "d", sequenceNumber: 2
        )
        linkItem.ogTitle = "SwiftUI Documentation"
        context.insert(linkItem)
        let linkFace = PestoMobile.CardFace.decide(.init(
            type: .url, text: linkItem.previewText, isConcealed: false, hasLinkPicture: false
        ))
        #expect(
            renderFace(linkItem, face: linkFace, media: CardMediaState(), inCollection: false)
                == renderFace(linkItem, face: linkFace, media: CardMediaState(), inCollection: true)
        )

        let samplePicture = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 160)).image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 240, height: 160))
        }
        let linkMedia = CardMediaState(linkPicture: samplePicture)
        #expect(
            renderFace(linkItem, face: .linkPicture, media: linkMedia, inCollection: false)
                == renderFace(linkItem, face: .linkPicture, media: linkMedia, inCollection: true)
        )
        let untitledItem = ClipboardItem(
            type: .url, sourceAppName: "Safari", previewText: "https://developer.apple.com/documentation/swiftui",
            contentHash: "h2b", byteSize: 50, deviceID: "d", sequenceNumber: 4
        )
        context.insert(untitledItem)
        let untitledLink = renderFace(untitledItem, face: .linkPicture, media: linkMedia, inCollection: false)
        #expect(renderFace(linkItem, face: .linkPicture, media: linkMedia, inCollection: false) != untitledLink)

        let colorItem = ClipboardItem(
            type: .color, sourceAppName: "Photos", previewText: "#2F7A49",
            contentHash: "h3", byteSize: 7, deviceID: "d", sequenceNumber: 3
        )
        colorItem.customTitle = "Basil accent"
        context.insert(colorItem)
        let colorFace = PestoMobile.CardFace.decide(.init(type: .color, text: "#2F7A49", isConcealed: false))
        let titledColorInAll = renderFace(colorItem, face: colorFace, media: CardMediaState(), inCollection: false)
        #expect(titledColorInAll == renderFace(colorItem, face: colorFace, media: CardMediaState(), inCollection: true))
        colorItem.customTitle = nil
        #expect(titledColorInAll != renderFace(
            colorItem,
            face: colorFace,
            media: CardMediaState(),
            inCollection: false
        ))
    }

    @Test("masked secret cards show foot glow while non-secret covered cards do not")
    @MainActor
    func whenCovered_thenOnlySecretsShowFootGlow() {
        #expect(CardGlowLayer.shows(on: .covered(isSecret: true)))
        #expect(!CardGlowLayer.shows(on: .covered(isSecret: false)))
    }
}
