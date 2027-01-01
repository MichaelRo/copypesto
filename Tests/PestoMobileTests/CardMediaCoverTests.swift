// SPDX-License-Identifier: MIT
import Foundation
import Testing
import UIKit
@testable import PestoCore
@testable import PestoMobile

@Suite("A covered iPhone card holds no pixels of its picture (ADR 0006)")
@MainActor
struct CardMediaCoverTests {
    private func still() -> CardMedia.Picture {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { ctx in
            UIColor.systemRed.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        return CardMedia.Picture(image: image, isAnimated: false)
    }

    private func picture(pending: Bool) -> ClipboardItem {
        let item = ClipboardItem(
            type: .image, sourceAppName: "Photos", previewText: "", contentHash: UUID().uuidString,
            byteSize: 512, deviceID: "test-device", sequenceNumber: 1
        )
        item.analysisPending = pending
        return item
    }

    @Test("a covered card does not load its picture or its link picture")
    func whenCardIsCovered_thenItsPictureIsNotLoaded() async {
        let state = CardMediaState()
        var pictureLoads = 0
        var linkLoads = 0
        await state.load(
            for: .init(id: UUID(), isShown: false, byteSize: 512, isConcealed: true),
            picture: {
                pictureLoads += 1
                return still()
            },
            linkPreview: {
                linkLoads += 1
                return nil
            }
        )
        #expect(pictureLoads == 0 && linkLoads == 0)
        #expect(state.picture == nil)
    }

    @Test("when the cover lifts, the picture loads at the clip's current size")
    func whenCoverLifts_thenThePictureLoads() async {
        let state = CardMediaState()
        let id = UUID()
        await state.load(for: .init(id: id, isShown: false, byteSize: 512, isConcealed: true), picture: { still() })
        await state.load(for: .init(id: id, isShown: false, byteSize: 4096, isConcealed: false), picture: { still() })
        #expect(state.picture != nil)
    }

    @Test("a card that becomes covered lets go of the picture it held")
    func whenCardBecomesCovered_thenTheHeldPictureGoes() async {
        let state = CardMediaState(picture: still(), linkPicture: still().image)
        await state.load(picture(pending: true), container: nil, isShown: false, isConcealed: true)
        #expect(state.picture == nil)
        #expect(state.linkPicture == nil)
    }

    private func secretPicture() -> ClipboardItem {
        let item = picture(pending: false)
        item.sensitivityRaw = SensitivityCategory.creditCard.rawValue
        item.sensitivityMaskedPreview = "•••• •••• •••• 4242"
        return item
    }

    @Test("a secret picture that has been shown loads its picture")
    func whenSecretPictureIsShown_thenCardMediaLoadsPicture() async {
        let state = CardMediaState()
        var loads = 0
        await state.load(secretPicture(), container: nil, isShown: true, isConcealed: false, loadPicture: { _, _ in
            loads += 1
            return still()
        })
        #expect(loads == 1)
        #expect(state.picture != nil)
        #expect(state.revealedText == nil)
    }

    @Test("a picture whose load fails once is loaded again, so the card does not stay on its placeholder")
    func whenPictureLoadFailsOnce_thenTheCardTriesAgain() async {
        let state = CardMediaState()
        var loads = 0
        await state.load(
            picture(pending: false), container: nil, isShown: false, isConcealed: false,
            loadPicture: { _, _ in
                loads += 1
                return loads == 1 ? nil : still()
            }
        )
        #expect(loads == 2)
        #expect(state.picture != nil)
    }

    @Test("a secret picture that is not shown decodes nothing, even if nothing else covers it")
    func whenSecretPictureIsNotShown_thenNoPictureIsDecoded() async {
        let state = CardMediaState()
        var loads = 0
        let loader: (UUID, Int) async -> CardMedia.Picture? = { _, _ in
            loads += 1
            return still()
        }
        let item = secretPicture()
        await state.load(item, container: nil, isShown: false, isConcealed: false, loadPicture: loader)
        await state.load(item, container: nil, isShown: false, isConcealed: true, loadPicture: loader)
        #expect(loads == 0)
        #expect(state.picture == nil)
    }

    @Test("hiding a shown secret picture lets go of its pixels")
    func whenSecretPictureHides_thenThePictureGoes() async {
        let state = CardMediaState()
        let item = secretPicture()
        await state.load(item, container: nil, isShown: true, isConcealed: false, loadPicture: { _, _ in still() })
        await state.load(item, container: nil, isShown: false, isConcealed: true, loadPicture: { _, _ in still() })
        #expect(state.picture == nil)
    }

    @Test("a secret hidden while it is being opened leaves no text behind")
    func whenHiddenDuringTheLoad_thenNoTextIsKept() async {
        let state = CardMediaState()
        let item = ClipboardItem(
            type: .text, sourceAppName: "Notes", previewText: "", contentHash: UUID().uuidString,
            byteSize: 16, deviceID: "test-device", sequenceNumber: 1
        )
        let (started, start) = AsyncStream.makeStream(of: Void.self)
        let (opened, open) = AsyncStream.makeStream(of: Void.self)
        let load = Task {
            await state.load(item, container: nil, isShown: true, isConcealed: false, loadPayload: { _, _ in
                start.finish()
                await Task.detached { for await _ in opened {} }.value
                return Data("4242 4242 4242 4242".utf8)
            })
        }
        for await _ in started {}
        load.cancel()
        state.discardOnDisappear()
        open.finish()
        await load.value
        #expect(state.revealedText == nil)
    }

    @Test("CardMediaState.Key changes when analysisPending clears or linkPreviews toggles")
    func whenPendingOrLinkPreviewsChanges_thenKeyChanges() {
        let id = UUID()
        let pending = CardMediaState.Key(id: id, isShown: false, isPending: true, linkPreviews: true)
        let settled = CardMediaState.Key(id: id, isShown: false, isPending: false, linkPreviews: true)
        let disabled = CardMediaState.Key(id: id, isShown: false, isPending: false, linkPreviews: false)
        #expect(pending != settled)
        #expect(settled != disabled)
    }
}
