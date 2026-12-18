// SPDX-License-Identifier: MIT
import AppKit
import os
import PestoCore
import PestoCoreNetworking
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// What the card's loading task depends on: the clip, whether it is still waiting to be judged (a picture is not
/// decoded while it waits for its verdict, ADR 0079), and its size (a still picture that becomes its GIF has another,
/// and is loaded again).
struct CardLoadKey: Hashable {
    let id: UUID
    let isPending: Bool
    let byteSize: Int
    let contentHash: String
    let previewsAllowed: Bool
    let linkPreviews: Bool
    /// A picture that holds a secret is decoded only while it is shown (ADR 0091).
    var secretPictureShown = false
}

// MARK: - Thumbnail loading

let cardLoadingLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "CardLoading")

extension ClipboardCard {
    var loadKey: CardLoadKey {
        CardLoadKey(
            id: item.id,
            isPending: item.analysisPending,
            byteSize: item.byteSize,
            contentHash: item.contentHash,
            previewsAllowed: previewsAllowed,
            linkPreviews: linkPreviews,
            secretPictureShown: revealedSecret == .picture
        )
    }

    /// What the card shows for its picture: the one it loaded, or the cached one at once so a card built again does not
    /// flash the placeholder first.
    var shownThumbnail: (image: NSImage, isAnimated: Bool)? {
        if pictureWaitsForVerdict || secretPictureStaysCovered { return nil }
        if let thumbnail, thumbnailByteSize == item.byteSize { return (thumbnail, thumbnailIsAnimated) }
        return ThumbnailCache.shared.entry(for: item.id, byteSize: item.byteSize).map { ($0.image, $0.isAnimated) }
    }

    func loadThumbnailIfNeeded() async {
        PerfSignposts.shelf.event("cardAppear", item.id.uuidString)
        let byteSize = item.byteSize
        guard previewsAllowed, item.type == .image || item.isSVGSource, !pictureWaitsForVerdict,
              !secretPictureStaysCovered else { return }
        if thumbnail != nil, thumbnailByteSize == byteSize { return }
        if let cached = ThumbnailCache.shared.entry(for: item.id, byteSize: byteSize) {
            thumbnail = cached.image
            thumbnailIsAnimated = cached.isAnimated
            thumbnailByteSize = byteSize
            return
        }
        defer { PerfSignposts.shelf.event("cardThumbnail", item.id.uuidString) }
        let id = item.id
        let service = await ThumbnailServices.shared.service(for: modelContext.container)
        guard !Task.isCancelled else { return }
        // Twice the card width covers a Retina display; the full-resolution bitmap is never decoded.
        guard let result = await service.thumbnail(for: id, maxPixel: 480),
              let image = await PreparedImage.image(from: result.data, animated: result.isAnimated),
              !Task.isCancelled else { return }
        ThumbnailCache.shared.store(.init(image: image, isAnimated: result.isAnimated, byteSize: byteSize), for: id)
        thumbnail = image
        thumbnailIsAnimated = result.isAnimated
        thumbnailByteSize = byteSize
    }

    func loadBarcodesIfNeeded() async {
        guard previewsAllowed,
              item.type == .image,
              !item.analysisPending,
              item.sensitivityRaw == nil,
              !item.isNSFW,
              !isCoveredForPrivacy,
              RuntimeConfiguration.current.mode != .uiTest,
              BarcodeDetector.cached(id: item.id, contentHash: item.contentHash) == nil else { return }
        let container = modelContext.container
        let itemID = item.id
        let contentHash = item.contentHash
        let data = await Task.detached(priority: .utility) {
            let context = ModelContext(container)
            var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == itemID })
            descriptor.fetchLimit = 1
            return (try? context.fetch(descriptor))?.first?.blob?.decryptedData()
        }.value
        guard !Task.isCancelled, let data else { return }
        _ = await BarcodeDetector.detect(id: itemID, contentHash: contentHash, imageData: { data })
    }

    func storeFetchedMetadata(_ result: URLPreviewResult) {
        if item.ogTitle != result.title { item.ogTitle = result.title }
        if item.ogSiteName != result.siteName { item.ogSiteName = result.siteName }
        if item.ogImageThumbnail != nil { item.ogImageThumbnail = nil }
    }

    func loadURLMetadataIfNeeded() async {
        guard item.type == .url, LinkPreviewPolicy.isEnabled(), previewsAllowed, item.sensitivityRaw == nil,
              let url = URL(string: item.displayPreviewText), LinkPreviewEligibility.isEligible(url),
              allowsLinkPreview(for: url) else
        {
            if item.type == .url, !LinkPreviewPolicy.isEnabled() {
                urlOGImage = nil
                urlOGImageIsAnimated = false
                urlFavicon = nil
            }
            return
        }
        // Decode the stored OG image (persisted from a previous fetch). Rows saved before the image store
        // existed still carry it inline until the launch-time migration moves it.
        let itemID = item.id
        let stored = await Task.detached(priority: .utility) { LinkPreviewImageStore().load(for: itemID) }.value
        guard !Task.isCancelled else { return }
        if let data = item.ogImageThumbnail ?? stored {
            urlOGImage = await PreparedImage.image(from: data, animated: data.isGIF)
            urlOGImageIsAnimated = data.isGIF
        } else {
            urlOGImage = nil
            urlOGImageIsAnimated = false
        }
        let hasStoredImage = (item.ogImageThumbnail ?? stored) != nil
        if !item.linkPreviewFetched, item.ogTitle != nil || item.ogSiteName != nil || hasStoredImage {
            derive {
                $0.linkPreviewFetched = true
                $0.linkPreviewVersion = ClipboardItem.currentLinkPreviewVersion
            }
            return
        }
        guard item.needsLinkPreviewFetch(hasStoredImage: hasStoredImage) else { return }

        // Fetch metadata if we don't have anything yet (first time this item is seen, or legacy poisoned v1 row).
        // The fetch ends in a save and a rebuild of the history index; it starts when the shelf is still, not
        // mid-scroll.
        await ActivityGate.shared.waitUntilQuiet()
        guard !Task.isCancelled, mayFetchPreview(), allowsLinkPreview(for: url) else { return }
        let fetching = PerfSignposts.shelf.begin("linkFetch")
        let fetchResult: Result<URLPreviewResult, any Error>
        do {
            fetchResult = try await .success(URLMetadataFetcher.shared.fetch(url: url, mayContinue: mayFetchPreview))
        } catch {
            fetchResult = .failure(error)
        }
        fetching.end()
        guard !Task.isCancelled, mayFetchPreview() else { return }
        switch fetchResult {
        case let .success(result):
            await applyFetchedPreview(result, stored: stored, itemID: itemID)
        case let .failure(error) where !LinkPreviewLoader.isTransient(error):
            let saving = PerfSignposts.shelf.begin("metadataSave")
            derive {
                $0.linkPreviewFetched = true
                $0.linkPreviewVersion = ClipboardItem.currentLinkPreviewVersion
            }
            saving.end()
        case .failure:
            break
        }
    }

    private func allowsLinkPreview(for url: URL) -> Bool {
        NSFWMode.Selection.current().allowsLinkPreview(url: url.absoluteString, isFlagged: item.isNSFW)
    }

    private func applyFetchedPreview(_ result: URLPreviewResult, stored: Data?, itemID: UUID) async {
        var explicit = false
        let learned = LearnedRuleStore.shared.applied()
        if nsfwMode.detectsContent, !item.isNSFW {
            let signals = NSFWURLDetector.LinkPreviewSignals(
                title: result.title,
                description: nil,
                siteName: result.siteName
            )
            explicit = LearnedSensitivityJudge.isExplicitLink(
                item.displayPreviewText, metadata: signals, rules: learned
            )
        }
        if nsfwMode.detectsContent, !item.isNSFW, !explicit, stored == nil,
           let data = result.ogImageData
        {
            explicit = await OnDeviceImageScreener().isSensitive(imageData: data)
        }
        guard !Task.isCancelled, mayFetchPreview() else { return }
        // Persist the image file off-main BEFORE writing metadata so a card recreated on `metadataNonce` change
        // always finds the image on disk.
        if let data = result.ogImageData, data != stored {
            await Task.detached(priority: .utility) {
                do {
                    try LinkPreviewImageStore().save(data, for: itemID)
                } catch {
                    cardLoadingLogger
                        .error("A link preview picture was not saved: \(error.localizedDescription, privacy: .public)")
                }
            }.value
        }
        guard !Task.isCancelled, mayFetchPreview() else { return }
        let saving = PerfSignposts.shelf.begin("metadataSave")
        derive(flagsContent: explicit) {
            storeFetchedMetadata(result)
            $0.linkPreviewFetched = true
            $0.linkPreviewVersion = ClipboardItem.currentLinkPreviewVersion
            if explicit { $0.isNSFW = true }
        }
        saving.end()
        if let data = result.ogImageData, data != stored || urlOGImage == nil {
            urlOGImage = await PreparedImage.image(from: data, animated: data.isGIF)
            urlOGImageIsAnimated = data.isGIF
        }
        if urlFavicon == nil, let data = result.faviconData { urlFavicon = await PreparedImage.image(from: data) }
    }

    /// A change that came from a fetch, not from the person: saved through the shelf's editor so a failure is not
    /// silent, and kept out of Undo. Flagging a card as explicit is a protection, so that failure is shown.
    private func derive(flagsContent: Bool = false, _ change: (ClipboardItem) -> Void) {
        if let clipEditor {
            clipEditor.applyDerived(to: item, changesFilter: flagsContent, reportsFailure: flagsContent, change)
        } else {
            change(item)
            do {
                try modelContext.saveOrRollback()
            } catch {
                cardLoadingLogger
                    .error("A derived change was not saved: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
