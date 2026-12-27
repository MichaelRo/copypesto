// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

public extension ClipboardItem {
    /// Downsampled JPEG thumbnail for the quick-insert set, kept under `QuickInsertPolicy.maxThumbnailBytes`.
    func quickInsertThumbnailData() -> Data? {
        guard type == .image else { return nil }
        return blob?.decryptedData().flatMap {
            ImageDownsampler.snapshotThumbnail(
                from: $0, maxPixel: QuickInsertPolicy.thumbnailMaxPixel,
                maxBytes: QuickInsertPolicy.maxThumbnailBytes,
                keepsTransparency: metadata.pictureSignals?.hasTransparency == true
            )
        }
    }

    /// The picture the keyboard copies, kept under `QuickInsertPictureStore.maxPictureBytes`.
    func quickInsertPictureData() -> Data? {
        guard type == .image else { return nil }
        return blob?.decryptedData().flatMap {
            ImageDownsampler.shareablePicture(
                from: $0, maxBytes: QuickInsertPictureStore.maxPictureBytes,
                keepsTransparency: metadata.pictureSignals?.hasTransparency == true
            )
        }
    }

    /// Names the picture a quick-insert thumbnail was made from without opening it: a stored picture is re-encrypted
    /// under a new nonce whenever it is replaced (a still upgraded to its GIF, say), so the nonce, the type and the
    /// hash change with it. nil for a clip with no picture.
    func quickInsertThumbnailRevision() -> String? {
        guard type == .image, let blob else { return nil }
        var hasher = SHA256()
        hasher.update(data: blob.nonceData)
        let transparent = metadata.pictureSignals?.hasTransparency == true
        hasher.update(data: Data("\(blob.mimeType)|\(contentHash)|\(byteSize)|\(transparent)".utf8))
        let digest = hasher.finalize().prefix(8).map { String(format: "%02x", $0) }.joined()
        return "\(QuickInsertPolicy.thumbnailVersion)-\(digest)"
    }
}
