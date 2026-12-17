// SPDX-License-Identifier: MIT
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import PestoCore
@testable import PestoMobile

@Suite("A card dragged out of the grid")
@MainActor
struct ClipDragTests {
    @Test("text goes out as text and a link as a URL, each with the clip's id for Pesto alone")
    func whenDragged_thenOtherAppsGetTheContent() throws {
        let id = UUID()
        let text = ClipDrag.provider(for: .text("basil"), clipID: id)
        #expect(text.hasItemConformingToTypeIdentifier(UTType.plainText.identifier))
        #expect(text.registeredTypeIdentifiers.contains(ClipDrag.clipIDType.identifier))

        let url = try #require(URL(string: "https://copypesto.net/"))
        let link = ClipDrag.provider(for: .link(url, text: url.absoluteString), clipID: id)
        #expect(link.hasItemConformingToTypeIdentifier(UTType.url.identifier))

        let png = ClipContent.picture(Data([1, 2, 3]), typeIdentifier: UTType.png.identifier)
        let picture = ClipDrag.provider(for: png, clipID: id)
        #expect(picture.hasItemConformingToTypeIdentifier(UTType.png.identifier))
    }

    @Test("A locked collection drag carries an internal ID without public content")
    func whenDragStaysInPesto_thenOnlyTheInternalIDIsRegistered() async {
        let id = UUID()
        let provider = ClipDrag.provider(for: nil, clipID: id)
        #expect(provider.registeredTypeIdentifiers == [ClipDrag.clipIDType.identifier])
        #expect(await ClipDrag.clipID(in: [provider]) == id)
    }

    @Test("a drop reads the clip's id back, and a drop from elsewhere has none")
    func whenDropped_thenTheIdComesBack() async {
        let id = UUID()
        let own = ClipDrag.provider(for: .text("basil"), clipID: id)
        #expect(await ClipDrag.clipID(in: [own]) == id)

        let foreign = NSItemProvider(object: "from another app" as NSString)
        #expect(await ClipDrag.clipID(in: [foreign]) == nil)
        #expect(!ClipDrag.isOwnDrag([foreign]))
        #expect(ClipDrag.isOwnDrag([own]))
    }

    @Test("masked secrets and NSFW cards allow drag on iOS while screen-share cover still blocks it")
    func whenSecretOrNSFWCardOnIOS_thenAllowsDragForFilingAndInMemoryTransfer() async throws {
        let library = try await MobileTestLibrary()
        let secretValue = "ghp_8fK2mQ9xLr4TzW7nB1vC6yH3sJ5dE0aGpU2i"
        try await library.service.ingest(#require(ClipCapture.text(secretValue)))
        let secret = try await library.settle()
        #expect(secret.sensitivityRaw != nil)

        let nsfw = try await library.add("sensitive photo")
        nsfw.isNSFW = true

        let secretConcealment = library.state.secretReveal.concealment(for: secret, nsfwMode: .blur)
        #expect(secretConcealment.isConcealed)
        #expect(secretConcealment.allowsDrag)

        let nsfwConcealment = library.state.secretReveal.concealment(for: nsfw, nsfwMode: .blur)
        #expect(nsfwConcealment.isNSFWBlurred)
        #expect(nsfwConcealment.allowsDrag)

        // Pinning a dragged masked secret succeeds on iOS.
        await library.state.pinDraggedClip(secret.id)
        #expect(secret.isPinned)

        // Screen-share / Hide Clip Contents cover still blocks drag.
        library.state.secretReveal.isHiddenByHand = true
        #expect(!library.state.secretReveal.concealment(for: secret, nsfwMode: .blur).allowsDrag)
        #expect(!library.state.secretReveal.concealment(for: nsfw, nsfwMode: .blur).allowsDrag)
    }
}
