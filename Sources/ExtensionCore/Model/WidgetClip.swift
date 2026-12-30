// SPDX-License-Identifier: MIT
import Foundation

/// One clip as the widget draws it (ADR 0023): what a widget shows, and a short text's whole content so a tile can
/// copy it in place.
public struct WidgetClip: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let kind: ClipboardType
    /// The start of the text (or a file's name), at most `WidgetSnapshotPolicy.maxPreviewCharacters`.
    public let text: String
    /// The whole text of a text, code, link or color clip of at most `WidgetSnapshotPolicy.maxFullTextBytes`, while
    /// the snapshot's budget lasts; nil for anything else, which a tile copies by opening Pesto.
    public let fullText: String?
    public let linkHost: String?
    public let linkPath: String?
    /// Six hex digits, without `#`.
    public let colorHex: String?
    /// Original color literal (e.g. `oklch(...)` / `rgba(...)`), preserved so widgets don't overwrite functional
    /// colors.
    public let colorLiteral: String?
    /// The app it came from, "Another device", or how it came in on this device.
    public let source: String?
    public let date: Date
    public let isPinned: Bool
    /// A JPEG at most `WidgetSnapshotPolicy.thumbnailMaxPixel` on its longer side, or a PNG for a transparent picture.
    public let thumbnail: Data?
    /// The app it came from, a key of `WidgetSnapshot.appIcons` (ADR 0023).
    public let sourceBundleID: String?
    /// The app's color as `#RRGGBB`, for the card's foot glow (ADR 0013).
    public let sourceColorHex: String?
    /// A screen capture or a transparent picture is placed as on the Mac and in the library (ADR 0015).
    public let pictureSignals: PictureSignals?
    /// Detected programming language for code clips (optional, backward-compatible).
    public let detectedLanguage: String?
    /// True for animated GIF images so widgets can display the sleek GIF badge (C6).
    public let isAnimated: Bool
    /// Semantic SF Symbol for file clips (C8).
    public let fileSymbol: String?
    /// Short uppercase file extension micro-tag (e.g. `PDF`, `ZIP`) for file clips (C8).
    public let fileExtension: String?
    /// Ingest-cached non-secret date/address specimen (C10e–f).
    public let entityHint: EntityCardSpecimen?

    public init(
        id: UUID, kind: ClipboardType, text: String, fullText: String? = nil, linkHost: String? = nil,
        linkPath: String? = nil, colorHex: String? = nil, colorLiteral: String? = nil, source: String? = nil,
        date: Date, isPinned: Bool = false, thumbnail: Data? = nil, sourceBundleID: String? = nil,
        sourceColorHex: String? = nil, pictureSignals: PictureSignals? = nil, detectedLanguage: String? = nil,
        isAnimated: Bool = false, fileSymbol: String? = nil, fileExtension: String? = nil,
        entityHint: EntityCardSpecimen? = nil
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.fullText = fullText
        self.linkHost = linkHost
        self.linkPath = linkPath
        self.colorHex = colorHex
        self.colorLiteral = colorLiteral
        self.source = source
        self.date = date
        self.isPinned = isPinned
        self.thumbnail = thumbnail
        self.sourceBundleID = sourceBundleID
        self.sourceColorHex = sourceColorHex
        self.pictureSignals = pictureSignals
        self.detectedLanguage = detectedLanguage
        self.isAnimated = isAnimated
        self.fileSymbol = fileSymbol
        self.fileExtension = fileExtension
        self.entityHint = entityHint
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(ClipboardType.self, forKey: .kind)
        text = try container.decode(String.self, forKey: .text)
        fullText = try container.decodeIfPresent(String.self, forKey: .fullText)
        linkHost = try container.decodeIfPresent(String.self, forKey: .linkHost)
        linkPath = try container.decodeIfPresent(String.self, forKey: .linkPath)
        colorHex = try container.decodeIfPresent(String.self, forKey: .colorHex)
        colorLiteral = try container.decodeIfPresent(String.self, forKey: .colorLiteral)
        source = try container.decodeIfPresent(String.self, forKey: .source)
        date = try container.decode(Date.self, forKey: .date)
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        thumbnail = try container.decodeIfPresent(Data.self, forKey: .thumbnail)
        sourceBundleID = try container.decodeIfPresent(String.self, forKey: .sourceBundleID)
        sourceColorHex = try container.decodeIfPresent(String.self, forKey: .sourceColorHex)
        pictureSignals = try container.decodeIfPresent(PictureSignals.self, forKey: .pictureSignals)
        detectedLanguage = try container.decodeIfPresent(String.self, forKey: .detectedLanguage)
        isAnimated = try container.decodeIfPresent(Bool.self, forKey: .isAnimated) ?? false
        fileSymbol = try container.decodeIfPresent(String.self, forKey: .fileSymbol)
        fileExtension = try container.decodeIfPresent(String.self, forKey: .fileExtension)
        entityHint = try container.decodeIfPresent(EntityCardSpecimen.self, forKey: .entityHint)
    }

    public func withThumbnail(_ thumbnail: Data?) -> WidgetClip {
        WidgetClip(
            id: id, kind: kind, text: text, fullText: fullText, linkHost: linkHost, linkPath: linkPath,
            colorHex: colorHex, colorLiteral: colorLiteral, source: source, date: date, isPinned: isPinned,
            thumbnail: thumbnail, sourceBundleID: sourceBundleID, sourceColorHex: sourceColorHex,
            pictureSignals: pictureSignals, detectedLanguage: detectedLanguage, isAnimated: isAnimated,
            fileSymbol: fileSymbol, fileExtension: fileExtension, entityHint: entityHint
        )
    }
}
