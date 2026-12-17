// SPDX-License-Identifier: MIT
import Foundation
import Observation
import PestoCore
import SwiftData
import UIKit

/// What a card loads after it appears: its picture, a link's preview picture, or a shown secret's text. Each is loaded
/// only for a card on screen, and a shown secret's text is dropped as soon as it hides again.
@MainActor
@Observable
final class CardMediaState {
    private(set) var picture: CardMedia.Picture?
    private(set) var linkPicture: UIImage?
    private(set) var linkAnimation: GIFFrames.Animation?
    private(set) var linkIsAnimated = false
    private(set) var revealedText: String?
    private var loadedByteSize: Int?

    var isAnimated: Bool {
        picture?.isAnimated == true
    }

    var isLinkAnimated: Bool {
        linkIsAnimated
    }

    init(picture: CardMedia.Picture? = nil, linkPicture: UIImage? = nil) {
        self.picture = picture
        self.linkPicture = linkPicture
    }

    struct Key: Hashable {
        let id: UUID
        let isShown: Bool
        var byteSize: Int = 0
        var isConcealed: Bool = false
        var isPending: Bool = false
        var linkPreviews: Bool = false
    }

    /// A picture that holds a secret is decoded only while it is shown (ADR 0091); every other picture, once nothing
    /// covers it.
    func load(
        _ item: ClipboardItem, container: ModelContainer?, isShown: Bool, isConcealed: Bool,
        fetchPreview: () async -> Bool = { false },
        loadPicture: ((UUID, Int) async -> CardMedia.Picture?)? = nil
    ) async {
        if isShown, item.type != .image {
            if let container, let data = await ClipContent.payload(itemID: item.id, container: container) {
                revealedText = HiddenClipReveal.revealed(type: item.type, payload: data)?.text
            } else {
                revealedText = HiddenClipReveal.revealed(type: item.type, payload: item.blob?.decryptedData())?.text
            }
        } else {
            revealedText = nil
        }
        if isConcealed || (item.type == .image && item.sensitivityRaw != nil && !isShown) {
            releaseMedia()
            return
        }
        switch item.type {
        case .image:
            guard picture == nil || loadedByteSize != item.byteSize else { return }
            let byteSize = item.byteSize
            let loaded = if let loadPicture {
                await loadPicture(item.id, byteSize)
            } else {
                await CardMedia.picture(
                    itemID: item.id, byteSize: byteSize, container: container, maxPixel: CardMedia.cardPixel
                )
            }
            guard !Task.isCancelled else { return }
            picture = loaded
            loadedByteSize = byteSize
        case .url where item.sensitivityRaw == nil:
            await loadLinkMedia(for: item.id, fetchPreview: fetchPreview)
        default:
            break
        }
    }

    private func loadLinkMedia(for itemID: UUID, fetchPreview: () async -> Bool) async {
        guard LinkPreviewPolicy.isEnabled() else {
            clearLinkMedia()
            return
        }
        if linkPicture == nil {
            let loaded = await CardMedia.linkMedia(for: itemID)
            guard !Task.isCancelled, LinkPreviewPolicy.isEnabled() else {
                if !LinkPreviewPolicy.isEnabled() { clearLinkMedia() }
                return
            }
            linkPicture = loaded.image
            linkIsAnimated = loaded.isAnimated
        }
        if await fetchPreview(), linkPicture == nil {
            guard !Task.isCancelled, LinkPreviewPolicy.isEnabled() else {
                if !LinkPreviewPolicy.isEnabled() { clearLinkMedia() }
                return
            }
            let loaded = await CardMedia.linkMedia(for: itemID)
            guard !Task.isCancelled, LinkPreviewPolicy.isEnabled() else {
                if !LinkPreviewPolicy.isEnabled() { clearLinkMedia() }
                return
            }
            linkPicture = loaded.image
            linkIsAnimated = loaded.isAnimated
        }
    }

    private func clearLinkMedia() {
        if linkPicture != nil { linkPicture = nil }
        if linkAnimation != nil { linkAnimation = nil }
        if linkIsAnimated { linkIsAnimated = false }
    }

    func load(
        for key: Key,
        picture loadPicture: () async -> CardMedia.Picture?,
        linkPreview loadLinkPreview: () async -> (image: UIImage?, isAnimated: Bool)? = { nil }
    ) async {
        if key.isConcealed {
            releaseMedia()
            return
        }
        if picture == nil || loadedByteSize != key.byteSize {
            if let loaded = await loadPicture(), !Task.isCancelled {
                picture = loaded
                loadedByteSize = key.byteSize
            }
        }
        if linkPicture == nil, let loadedLink = await loadLinkPreview(), !Task.isCancelled {
            linkPicture = loadedLink.image
            linkIsAnimated = loadedLink.isAnimated
        }
    }

    /// A covered card holds no pixels of its clip: a picture waiting for its verdict, or one the content filter
    /// blurred, is not decoded until the cover lifts, and what was held goes (ADR 0079). The task key carries the
    /// cover, so lifting it loads the picture at its current size, a GIF fetched meanwhile included.
    private func releaseMedia() {
        if picture != nil { picture = nil }
        if linkPicture != nil { linkPicture = nil }
        if linkAnimation != nil { linkAnimation = nil }
        if linkIsAnimated { linkIsAnimated = false }
        loadedByteSize = nil
    }

    /// Plays a GIF only for a card that stayed on screen (`GIFPlayback.settleDelay`): a card scrolled past while the
    /// grid moves decodes nothing. Cancelled with the card's task, it decodes nothing at all.
    func animate(
        settleDelay: Duration = GIFPlayback.settleDelay,
        decode: () async -> GIFFrames.Animation?,
        linkDecode: (() async -> GIFFrames.Animation?)? = nil
    ) async {
        let needsPicture = picture?.isAnimated == true && picture?.animation == nil
        let needsLink = linkIsAnimated && linkAnimation == nil
        guard needsPicture || needsLink else { return }
        try? await Task.sleep(for: settleDelay)
        guard !Task.isCancelled else { return }
        if needsPicture, let animation = await decode(), !Task.isCancelled {
            picture?.animation = animation
        }
        if needsLink, let animation = await linkDecode?(), !Task.isCancelled {
            linkAnimation = animation
        }
    }

    /// The card left the screen: its frames (up to 12 MB) go, the still stays.
    func dropAnimation() {
        picture?.animation = nil
        linkAnimation = nil
    }
}
