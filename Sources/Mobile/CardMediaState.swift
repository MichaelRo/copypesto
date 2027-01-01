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
    /// How often the card let its media go on a disappearance. A grid cell that stays on screen while the list changes
    /// around it gets overlapping appearances, and its last message can be a disappearance: the count is part of the
    /// load's key, so a card that is still there loads again and one that is gone does nothing.
    private(set) var discards = 0
    private var loadedByteSize: Int?
    private var loadedLinkContentHash: String?

    var isAnimated: Bool {
        picture?.isAnimated == true
    }

    var isLinkAnimated: Bool {
        linkIsAnimated
    }

    init(picture: CardMedia.Picture? = nil, linkPicture: UIImage? = nil, revealedText: String? = nil) {
        self.picture = picture
        self.linkPicture = linkPicture
        self.revealedText = revealedText
    }

    struct Key: Hashable {
        let id: UUID
        let isShown: Bool
        var byteSize: Int = 0
        var contentHash: String = ""
        var isConcealed: Bool = false
        var isPending: Bool = false
        var linkPreviews: Bool = false
        var allowsLinkPreview: Bool = true
        var discards: Int = 0
    }

    /// A picture that holds a secret is decoded only while it is shown (ADR 0003); every other picture, once nothing
    /// covers it.
    func load(
        _ item: ClipboardItem, container: ModelContainer?, isShown: Bool, isConcealed: Bool,
        mayRetry: () -> Bool = { true },
        fetchPreview: (Bool) async -> Bool = { _ in false },
        loadPayload: ((UUID, String) async -> Data?)? = nil,
        loadPicture: ((UUID, Int) async -> CardMedia.Picture?)? = nil,
        loadLinkMedia: ((UUID) async -> (image: UIImage?, isAnimated: Bool))? = nil,
        waitUntilQuiet: () async -> Void = { await ActivityGate.shared.waitUntilQuiet() }
    ) async {
        if isShown, item.type != .image {
            let payload = if let loadPayload {
                await loadPayload(item.id, item.contentHash)
            } else if let container {
                await ClipContent.payload(itemID: item.id, contentHash: item.contentHash, container: container)
            } else {
                item.blob?.decryptedData()
            }
            // Hidden or gone while it was being opened: the release has already run, so nothing may be kept.
            guard !Task.isCancelled else { return }
            revealedText = HiddenClipReveal.revealed(type: item.type, payload: payload)?.text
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
            let id = item.id
            let byteSize = item.byteSize
            let allowsBackdrop = item.sensitivityRaw == nil && !item.isNSFW && !item.isAlwaysCovered
                && !item.analysisPending && !isConcealed
            let loaded = await PictureLoadRetry.load(mayRetry: mayRetry, attempt: {
                if let loadPicture {
                    await loadPicture(id, byteSize)
                } else {
                    await CardMedia.picture(
                        itemID: id, byteSize: byteSize, container: container, maxPixel: CardMedia.cardPixel,
                        allowsBackdrop: allowsBackdrop
                    )
                }
            })
            guard !Task.isCancelled else { return }
            picture = loaded
            loadedByteSize = byteSize
        case .url where item.sensitivityRaw == nil:
            await loadLinkMediaIfNeeded(
                for: item.id,
                contentHash: item.contentHash,
                fetchPreview: fetchPreview,
                loadLinkMedia: loadLinkMedia,
                waitUntilQuiet: waitUntilQuiet
            )
        default:
            break
        }
    }

    private func loadLinkMediaIfNeeded(
        for itemID: UUID,
        contentHash: String,
        fetchPreview: (Bool) async -> Bool,
        loadLinkMedia: ((UUID) async -> (image: UIImage?, isAnimated: Bool))?,
        waitUntilQuiet: () async -> Void
    ) async {
        guard LinkPreviewPolicy.isEnabled() else {
            clearLinkMedia()
            return
        }
        if loadedLinkContentHash != nil, loadedLinkContentHash != contentHash {
            clearLinkMedia()
        }
        if linkPicture == nil, loadLinkMedia == nil,
           let cached = CardMedia.cachedLinkMedia(for: itemID, contentHash: contentHash)
        {
            applyLoadedLinkMedia(cached, itemID: itemID, contentHash: contentHash, caches: false)
        }
        // Wait for scrolling to settle before decrypting off-disk link previews or starting network requests.
        if linkPicture == nil {
            await waitUntilQuiet()
            guard await loadStoredLinkMedia(
                for: itemID, contentHash: contentHash, loadLinkMedia: loadLinkMedia
            ) else { return }
        }
        guard await fetchPreview(linkPicture != nil), linkPicture == nil else { return }
        _ = await loadStoredLinkMedia(for: itemID, contentHash: contentHash, loadLinkMedia: loadLinkMedia)
    }

    private func loadStoredLinkMedia(
        for itemID: UUID,
        contentHash: String,
        loadLinkMedia: ((UUID) async -> (image: UIImage?, isAnimated: Bool))?
    ) async
    -> Bool {
        guard !Task.isCancelled, LinkPreviewPolicy.isEnabled() else {
            if !LinkPreviewPolicy.isEnabled() { clearLinkMedia() }
            return false
        }
        let loaded = if let loadLinkMedia {
            await loadLinkMedia(itemID)
        } else {
            await CardMedia.linkMedia(for: itemID)
        }
        guard !Task.isCancelled, LinkPreviewPolicy.isEnabled() else {
            if !LinkPreviewPolicy.isEnabled() { clearLinkMedia() }
            return false
        }
        applyLoadedLinkMedia(loaded, itemID: itemID, contentHash: contentHash, caches: loadLinkMedia == nil)
        return true
    }

    private func applyLoadedLinkMedia(
        _ loaded: (image: UIImage?, isAnimated: Bool),
        itemID: UUID,
        contentHash: String,
        caches: Bool
    ) {
        linkPicture = loaded.image
        linkIsAnimated = loaded.isAnimated
        loadedLinkContentHash = contentHash
        if caches, let image = loaded.image {
            CardMedia.cacheLinkMedia(image, isAnimated: loaded.isAnimated, for: itemID, contentHash: contentHash)
        }
    }

    private func clearLinkMedia() {
        if linkPicture != nil { linkPicture = nil }
        if linkAnimation != nil { linkAnimation = nil }
        if linkIsAnimated { linkIsAnimated = false }
        loadedLinkContentHash = nil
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

    /// A covered or off-screen card holds no decoded pixels of its clip: a picture waiting for its verdict, blurred, or
    /// scrolled off screen drops its decoded bitmaps (backstopped by `ThumbnailCache` and `CardMedia.linkStillCache`).
    func releaseMedia() {
        if picture != nil { picture = nil }
        if linkPicture != nil { linkPicture = nil }
        if linkAnimation != nil { linkAnimation = nil }
        if linkIsAnimated { linkIsAnimated = false }
        if revealedText != nil { revealedText = nil }
        loadedByteSize = nil
        loadedLinkContentHash = nil
    }

    func discardOnDisappear() {
        releaseMedia()
        discards &+= 1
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
