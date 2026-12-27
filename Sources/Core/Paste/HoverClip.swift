// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// An open hover card can outlive the SwiftData clip and its blob.
public struct HoverClip: Sendable {
    public let id: UUID
    public let collectionID: UUID?
    public let type: ClipboardType
    public let sensitivity: SensitivityCategory?
    public let preview: String
    public let mediaPreview: String
    public let text: String
    public let byteSize: Int
    public let detectedLanguage: String?
    public let customTitle: String?
    public let userNote: String?
    public let ogTitle: String?
    public let ogSiteName: String?
    public let pinnedHotkeyIndex: Int?
    public let canCopyRecognizedText: Bool
    public let recognizedText: String?
    public let isTemplate: Bool
    public let mimeType: String?
    public let media: Data?
    public let mediaIsAnimated: Bool

    public let isRemote: Bool
    public let copiedAt: Date
    public let textLength: Int
    public let pixelWidth: Int?
    public let pixelHeight: Int?
    public let pasteCount: Int

    public init(
        item: ClipboardItem, text: String? = nil, media: Data? = nil,
        mediaIsAnimated: Bool = false, canCopyRecognizedText: Bool = false,
        recognizedText: String? = nil
    ) {
        id = item.id
        collectionID = item.collectionID
        type = item.type
        sensitivity = item.sensitivity
        preview = item.gridPreview
        mediaPreview = item.sensitivityRaw == nil && (type == .image || type == .file)
            ? item.displayPreviewText : preview
        self.text = text ?? preview
        byteSize = item.byteSize
        detectedLanguage = item.detectedLanguage
        customTitle = item.customTitle
        userNote = item.userNote
        ogTitle = item.ogTitle
        ogSiteName = item.ogSiteName
        pinnedHotkeyIndex = item.pinnedHotkeyIndex
        self.canCopyRecognizedText = canCopyRecognizedText
        self.recognizedText = recognizedText
        isTemplate = item.isTemplate
        mimeType = item.mimeType
        self.media = media
        self.mediaIsAnimated = mediaIsAnimated
        isRemote = item.isRemote
        copiedAt = item.copiedAt
        textLength = item.textLength
        pixelWidth = item.pixelWidth
        pixelHeight = item.pixelHeight
        pasteCount = item.pasteCount
    }
}

public extension StorageService {
    func hoverClip(
        id: UUID, collectionLock: CollectionLock = .none, scope: UUID? = nil, secretShown: Bool = false,
        showsNSFW: Bool = false, needsMedia: Bool = true
    ) async throws
    -> HoverClip? {
        guard !Task.isCancelled,
              let item = try hoverItem(id: id, collectionLock: collectionLock, scope: scope) else { return nil }
        let mode = nsfwModeProvider()
        let concealment = CardConcealment(
            item: item, nsfwMode: mode, nsfwShown: showsNSFW, secretShown: secretShown
        )
        guard concealment.allowsHoverDetail else { return nil }
        guard item.sensitivityRaw == nil else { return HoverClip(item: item) }
        let canRead = DetailPopoverContent.canRead(byteSize: item.byteSize)
        let text = canRead && item.type != .image && item.type != .color ? ClipText.full(of: item) : nil
        let offersRecognizedText = RecognizedText.isOffered(for: item, store: recognizedTexts)
        let fullRecognized = offersRecognizedText ? RecognizedText.text(of: item, store: recognizedTexts) : nil

        let rawBlobData: Data?
        let isMimeAnimated: Bool
        let isSVG = item.isSVGSource
        var media: Data?
        var animated = false
        if needsMedia {
            if canRead, item.type == .image || isSVG, let blob = item.blob {
                isMimeAnimated = blob.mimeType == "com.compuserve.gif" || blob.mimeType == "public.gif"
                if !isMimeAnimated, let cached = ThumbnailService.cachedHoverStill(for: id) {
                    rawBlobData = nil
                    media = cached
                } else {
                    rawBlobData = blob.decryptedData()
                }
            } else {
                rawBlobData = nil
                isMimeAnimated = false
                if item.type == .url, LinkPreviewPolicy.isEnabled() {
                    media = item.ogImageThumbnail ?? linkPreviews.load(for: id)
                }
            }
        } else {
            rawBlobData = nil
            isMimeAnimated = false
        }

        if let rawBlobData {
            (media, animated) = await ThumbnailService.sanitizedHoverMedia(
                id: id, from: rawBlobData, isSVG: isSVG, isMimeAnimated: isMimeAnimated
            )
            guard !Task.isCancelled, !item.isDeleted else { return nil }
        }
        return HoverClip(
            item: item, text: text, media: media, mediaIsAnimated: animated || media?.isGIF == true,
            canCopyRecognizedText: RecognizedText.isOffered(for: item, store: recognizedTexts),
            recognizedText: fullRecognized
        )
    }

    func hoverRecognizedText(
        id: UUID, collectionLock: CollectionLock, scope: UUID?
    ) throws
    -> String? {
        guard !Task.isCancelled,
              let item = try hoverItem(id: id, collectionLock: collectionLock, scope: scope),
              item.sensitivityRaw == nil, !item.analysisPending else { return nil }
        return RecognizedText.text(of: item, store: recognizedTexts)
    }

    private func hoverItem(id: UUID, collectionLock: CollectionLock, scope: UUID?) throws -> ClipboardItem? {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let item = try modelContext.fetch(descriptor).first,
              collectionLock.admits(collectionID: item.collectionID, in: scope) else { return nil }
        return item
    }
}
