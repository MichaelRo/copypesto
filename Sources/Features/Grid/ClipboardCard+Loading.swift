// SPDX-License-Identifier: MIT
import AppKit
import os
import PestoCore
import PestoCoreNetworking
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// What the card's loading task depends on: the clip, whether it is still waiting to be judged (a picture is not
/// decoded while it waits for its verdict, ADR 0006), and its size (a still picture that becomes its GIF has another,
/// and is loaded again).
struct CardLoadKey: Hashable {
    let id: UUID
    let isPending: Bool
    let byteSize: Int
    let contentHash: String
    let previewsAllowed: Bool
    let linkPreviews: Bool
    let sensitivityRaw: String?
    let isNSFW: Bool
    let isAlwaysCovered: Bool
    /// A picture that holds a secret is decoded only while it is shown (ADR 0003).
    var secretPictureShown = false
    var mediaDiscards = 0
}

// MARK: - Thumbnail loading

let cardLoadingLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "CardLoading")

struct ShownThumbnail {
    let image: NSImage
    let isAnimated: Bool
    let backdrop: NSImage?
}

extension ClipboardCard {
    var cardSizeRaw: String {
        settings.cardSizeRaw
    }

    var cardWidth: Int {
        settings.cardWidth
    }

    var nsfwModeRaw: String {
        settings.nsfwModeRaw
    }

    var linkPreviews: Bool {
        settings.linkPreviews
    }

    var cardDimensions: CGSize {
        CardSize.dimensions(sizeRaw: cardSizeRaw, customWidth: cardWidth)
    }

    /// Blank frame rendered while History Lock is on so SwiftUI never decrypts preview or metadata during a lock pass.
    @ViewBuilder
    var bodyContent: some View {
        if previewsAllowed {
            cardWithModifiers
        } else {
            Color.clear
                .frame(width: cardDimensions.width, height: cardDimensions.height)
                .accessibilityHidden(true)
        }
    }

    var loadKey: CardLoadKey {
        CardLoadKey(
            id: item.id,
            isPending: item.analysisPending,
            byteSize: item.byteSize,
            contentHash: item.contentHash,
            previewsAllowed: previewsAllowed,
            linkPreviews: linkPreviews,
            sensitivityRaw: item.sensitivityRaw,
            isNSFW: item.isNSFW,
            isAlwaysCovered: item.isAlwaysCovered,
            secretPictureShown: revealedSecret == .picture,
            mediaDiscards: mediaDiscards
        )
    }

    /// What the card shows for its picture: the one it loaded, or the cached one at once so a card built again does not
    /// flash the placeholder first.
    var shownThumbnail: ShownThumbnail? {
        if pictureWaitsForVerdict || secretPictureStaysCovered { return nil }
        if let thumbnail, thumbnailByteSize == item.byteSize {
            return ShownThumbnail(image: thumbnail, isAnimated: thumbnailIsAnimated, backdrop: thumbnailBackdrop)
        }
        return ThumbnailCache.shared.entry(for: item.id, byteSize: item.byteSize).map {
            ShownThumbnail(image: $0.image, isAnimated: $0.isAnimated, backdrop: $0.backdrop)
        }
    }

    func loadThumbnailIfNeeded() async {
        PerfSignposts.shelf.event("cardAppear", item.id.uuidString)
        let byteSize = item.byteSize
        guard previewsAllowed, item.type == .image || item.isSVGSource, !pictureWaitsForVerdict,
              !secretPictureStaysCovered else { return }
        if thumbnail != nil, thumbnailByteSize == byteSize { return }
        if let cached = ThumbnailCache.shared.entry(for: item.id, byteSize: byteSize) {
            thumbnail = cached.image
            thumbnailBackdrop = cached.backdrop
            thumbnailIsAnimated = cached.isAnimated
            thumbnailByteSize = byteSize
            return
        }
        defer { PerfSignposts.shelf.event("cardThumbnail", item.id.uuidString) }
        let id = item.id
        let allowBackdrop = item.sensitivityRaw == nil && !item.isNSFW && !item.isAlwaysCovered && !item.analysisPending
        let container = modelContext.container
        // Quantize to the active card size at 2x Retina (320 Small, 400 Medium, 480 Large) so Medium cards do not
        // allocate 44% larger offscreen bitmaps than they can display.
        let targetPixel = min(480, max(320, Int((cardDimensions.width * 2).rounded())))
        let loaded = await PictureLoadRetry.load(mayRetry: mayFetchPreview, attempt: {
            await Self.decodedThumbnail(
                for: id, container: container, maxPixel: targetPixel, includeBackdrop: allowBackdrop
            )
        })
        guard let (result, prepared) = loaded, !Task.isCancelled else { return }
        ThumbnailCache.shared.store(
            .init(
                image: prepared.image,
                isAnimated: result.isAnimated,
                byteSize: byteSize,
                backdrop: prepared.backdrop,
                encodedCostBytes: result.data.count
            ),
            for: id
        )
        thumbnail = prepared.image
        thumbnailBackdrop = prepared.backdrop
        thumbnailIsAnimated = result.isAnimated
        thumbnailByteSize = byteSize
    }

    /// One try, holding a decode permit only while it runs: a card waiting to try again does not hold up the others.
    private static func decodedThumbnail(
        for id: UUID, container: ModelContainer, maxPixel: Int, includeBackdrop: Bool
    ) async
    -> (ThumbnailService.Thumbnail, (image: NSImage, backdrop: NSImage?))? {
        guard await MacScrollDecodeLimiter.shared.acquire() else { return nil }
        defer { Task { await MacScrollDecodeLimiter.shared.release() } }
        guard !Task.isCancelled else { return nil }
        let service = await ThumbnailServices.shared.service(for: container)
        guard !Task.isCancelled,
              let result = await service.thumbnail(for: id, maxPixel: maxPixel),
              let prepared = await PreparedImage.imageAndBackdrop(
                  from: result.data, animated: result.isAnimated, includeBackdrop: includeBackdrop
              ) else { return nil }
        return (result, prepared)
    }

    func storeFetchedMetadata(_ result: URLPreviewResult) {
        if item.ogTitle != result.title { item.ogTitle = result.title }
        if item.ogSiteName != result.siteName { item.ogSiteName = result.siteName }
        if item.ogImageThumbnail != nil { item.ogImageThumbnail = nil }
    }

    /// A card that left the screen keeps the picture it had.
    private func showLinkPicture(_ data: Data) async {
        let prepared = await PreparedImage.image(from: data, animated: data.isGIF)
        guard !Task.isCancelled else { return }
        urlOGImage = prepared
        urlOGImageIsAnimated = data.isGIF
    }

    /// Decodes the picture kept from an earlier fetch and returns what the image store holds. Rows saved before that
    /// store existed carry it inline until the launch-time migration moves it.
    private func showStoredLinkPicture() async -> Data? {
        let itemID = item.id
        let stored = await Task.detached(priority: .utility) { LinkPreviewImageStore().load(for: itemID) }.value
        guard !Task.isCancelled else { return stored }
        if let data = item.ogImageThumbnail ?? stored {
            await showLinkPicture(data)
        } else {
            urlOGImage = nil
            urlOGImageIsAnimated = false
        }
        return stored
    }

    func loadURLMetadataIfNeeded() async {
        guard item.type == .url, LinkPreviewPolicy.isEnabled(), previewsAllowed, mayFetchPreview(),
              item.sensitivityRaw == nil,
              let url = URL(string: item.displayPreviewText), LinkPreviewEligibility.isEligible(url),
              allowsLinkPreview(for: url) else
        {
            if urlOGImage != nil || urlFavicon != nil {
                urlOGImage = nil
                urlOGImageIsAnimated = false
                urlFavicon = nil
            }
            return
        }
        let itemID = item.id
        let stored = await showStoredLinkPicture()
        guard !Task.isCancelled else { return }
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
        case let .failure(error) where LinkPreviewLoader.marksClipAsFetched(after: error):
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
            await showLinkPicture(data)
            guard !Task.isCancelled else { return }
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
