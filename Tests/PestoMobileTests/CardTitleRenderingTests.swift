// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import PestoCore
@testable import PestoMobile

@Suite("A person's title on the iPhone's cards (ADR 0094)")
@MainActor
struct CardTitleRenderingTests {
    private func makeItem(
        in context: ModelContext,
        type: ClipboardType,
        preview: String,
        custom: String? = nil,
        page: String? = nil,
        sensitivity: SensitivityCategory? = nil,
        nsfw: Bool = false
    )
    -> ClipboardItem {
        let item = ClipboardItem(
            type: type, sourceAppName: "Safari", previewText: preview, sensitivity: sensitivity,
            sensitivityMaskedPreview: sensitivity == nil ? nil : "\u{2022}\u{2022}\u{2022}\u{2022} 1111",
            contentHash: UUID().uuidString, byteSize: max(preview.utf8.count, 1024), deviceID: "d", sequenceNumber: 1
        )
        item.customTitle = custom
        item.ogTitle = page
        item.isNSFW = nsfw
        context.insert(item)
        return item
    }

    private func render(
        _ item: ClipboardItem, face: PestoMobile.CardFace, appState: MobileAppState, media: CardMediaState = .init(),
        showsPersonTitle: Bool = true
    )
    throws -> Data {
        let size = CGSize(width: 179, height: CardGridLayout.cardHeight(forWidth: 179))
        let view = ClipCardFace(
            item: item, face: face, media: media, width: size.width, revision: ClipCard.Revision(item),
            showsPersonTitle: showsPersonTitle
        )
        .frame(width: size.width, height: size.height)
        .background(Color.white)
        .environment(\.pestoSurface, .white)
        .environment(appState)
        let host = UIHostingController(rootView: view)
        host.overrideUserInterfaceStyle = .light
        host.view.bounds = CGRect(origin: .zero, size: size)
        host.view.layoutIfNeeded()
        return UIGraphicsImageRenderer(size: size).pngData { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
    }

    @Test("a link draws the person's title and its page title together, and each alone differs from both")
    func whenLinkHasBothTitles_thenBothAreDrawn() async throws {
        let library = try await MobileTestLibrary()
        let context = try ModelContext(ModelContainerSetup.makeInMemory())
        let url = "https://developer.apple.com/documentation/swiftui/view"
        let face = PestoMobile.CardFace.decide(.init(type: .url, text: url, isConcealed: false))
        let both = try render(
            makeItem(in: context, type: .url, preview: url, custom: "SwiftUI notes", page: "View | Apple Developer"),
            face: face, appState: library.state
        )
        let pageOnly = try render(
            makeItem(in: context, type: .url, preview: url, page: "View | Apple Developer"),
            face: face, appState: library.state
        )
        let customOnly = try render(
            makeItem(in: context, type: .url, preview: url, custom: "SwiftUI notes"), face: face,
            appState: library.state
        )
        #expect(both != pageOnly && both != customOnly && pageOnly != customOnly)
    }

    @Test("a link with a picture draws the kicker over the page title in its pill")
    func whenLinkPictureHasBothTitles_thenBothAreDrawn() async throws {
        let library = try await MobileTestLibrary()
        let context = try ModelContext(ModelContainerSetup.makeInMemory())
        let url = "https://developer.apple.com/documentation/swiftui/view"
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 160)).image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 240, height: 160))
        }
        let media = CardMediaState(linkPicture: picture)
        let both = try render(
            makeItem(in: context, type: .url, preview: url, custom: "SwiftUI notes", page: "View | Apple Developer"),
            face: .linkPicture, appState: library.state, media: media
        )
        let pageOnly = try render(
            makeItem(in: context, type: .url, preview: url, page: "View | Apple Developer"),
            face: .linkPicture, appState: library.state, media: media
        )
        let customOnly = try render(
            makeItem(in: context, type: .url, preview: url, custom: "SwiftUI notes"),
            face: .linkPicture, appState: library.state, media: media
        )
        #expect(both != pageOnly && both != customOnly && pageOnly != customOnly)
    }

    @Test("a hidden secret shows its title and a screen-share cover shows none")
    func whenSecretIsCovered_thenTheTitleFollowsTheCover() async throws {
        let library = try await MobileTestLibrary()
        let context = try ModelContext(ModelContainerSetup.makeInMemory())
        let titled = makeItem(in: context, type: .text, preview: "4111", custom: "Work Visa", sensitivity: .creditCard)
        let untitled = makeItem(in: context, type: .text, preview: "4111", sensitivity: .creditCard)
        let secret = PestoMobile.CardFace.covered(isSecret: true)
        #expect(
            try render(titled, face: secret, appState: library.state)
                != render(untitled, face: secret, appState: library.state)
        )
        let shared = PestoMobile.CardFace.covered(isSecret: false)
        #expect(
            try render(titled, face: shared, appState: library.state, showsPersonTitle: false)
                == render(untitled, face: shared, appState: library.state, showsPersonTitle: false)
        )
    }

    @Test("a blurred sensitive clip shows its title above the eye")
    func whenContentFilterCovers_thenTheTitleShows() async throws {
        let library = try await MobileTestLibrary()
        let context = try ModelContext(ModelContainerSetup.makeInMemory())
        let titled = makeItem(in: context, type: .text, preview: "x", custom: "Reference", nsfw: true)
        let untitled = makeItem(in: context, type: .text, preview: "x", nsfw: true)
        let face = PestoMobile.CardFace.covered(isSecret: false)
        #expect(
            try render(titled, face: face, appState: library.state)
                != render(untitled, face: face, appState: library.state)
        )
    }
}
