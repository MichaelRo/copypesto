// SPDX-License-Identifier: MIT
import Foundation
import UniformTypeIdentifiers

/// The bounds of the sealed inbox the share extension writes and the app empties (ADR 0021). A share extension runs
/// under a memory limit near 120 MB, so a picture it keeps is a fifth of what one copy may be on a Mac
/// (`ClipSizePolicy`); a larger one is scaled down to `maxConvertedPixel` on its longer side, or refused.
public enum InboxPolicy {
    public static let textTypeIdentifier = UTType.utf8PlainText.identifier
    public static let pdfTypeIdentifier = UTType.pdf.identifier
    public static let fileURLTypeIdentifier = UTType.fileURL.identifier
    public static let collectionFileTypeIdentifier = "net.copypesto.pesto.collection"

    /// Picture formats ingest stores as they are; anything else is converted to PNG first.
    public static let storedPictureTypes: Set<String> = [
        UTType.png.identifier, UTType.jpeg.identifier, UTType.heic.identifier, UTType.tiff.identifier,
        UTType.gif.identifier, UTType.webP.identifier
    ]

    public static let maxTextBytes = ClipSizePolicy.maxTextBytes
    public static let maxPDFBytes = 10 * ClipSizePolicy.megabyte
    public static let maxPictureBytes = 20 * ClipSizePolicy.megabyte
    public static let maxConvertedPixel = 2560
    public static let maxPendingFiles = 50
    public static let maxPendingBytes = 200 * ClipSizePolicy.megabyte
    /// A file the app could not ingest for a reason other than the content (the store would not save) is tried again
    /// at the next activation, and removed once it is this old.
    public static let maxAge: TimeInterval = 7 * 86_400
    static let maxTypeIdentifierBytes = 128

    /// Header (including X-Wing v2 encapsulated key), plaintext framing and the AEAD tag around the largest payload.
    public static var maxFileBytes: Int {
        maxPictureBytes + 4096
    }

    /// What happens to a picture of a stored format that the share sheet read from a file.
    public enum PictureHandling: Equatable, Sendable {
        case keep
        case scaleDown
        case refuse
    }

    /// A picture within the limit is kept as it is. A larger one is scaled down to a still, except a GIF: that would
    /// keep one frame of an animation under a name that promised the whole of it, so it is refused instead.
    public static func handling(ofStoredPictureType typeIdentifier: String, byteCount: Int) -> PictureHandling {
        if byteCount <= maxPictureBytes { return .keep }
        return typeIdentifier == UTType.gif.identifier ? .refuse : .scaleDown
    }

    public static func accepts(typeIdentifier: String) -> Bool {
        typeIdentifier == textTypeIdentifier
            || typeIdentifier == pdfTypeIdentifier
            || typeIdentifier == fileURLTypeIdentifier
            || typeIdentifier == collectionFileTypeIdentifier
            || storedPictureTypes.contains(typeIdentifier)
    }

    public static func limit(forTypeIdentifier typeIdentifier: String) -> Int {
        switch typeIdentifier {
        case textTypeIdentifier, fileURLTypeIdentifier: maxTextBytes
        case pdfTypeIdentifier: maxPDFBytes
        default: maxPictureBytes
        }
    }
}
