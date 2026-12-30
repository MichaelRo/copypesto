// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

public extension QuickInsertEntry {
    /// The picture itself, moving if it moves; nil when only its thumbnail is kept outside Pesto (ADR 0022).
    func wholePicture(gifs: QuickInsertGIFStore?, pictures: QuickInsertPictureStore?, key: SymmetricKey?) -> Data? {
        isAnimated ? gifs?.open(id: id, revision: thumbnailRevision, key: key) : pictures?.picture(for: self, key: key)
    }
}
