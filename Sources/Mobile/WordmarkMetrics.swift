// SPDX-License-Identifier: MIT
import CoreGraphics

enum WordmarkMetrics {
    /// The view box of `PestoWordmark.svg` (design/master, ADR 0100): the lowercase wordmark's ink box, descender
    /// included.
    static let aspectRatio: CGFloat = 95.38 / 32
    /// 25 pt keeps the x-height the capital-P wordmark had at 28 pt, since the new box is cut to a descender and the
    /// x-height is a larger share of it.
    static let baseHeight: CGFloat = 25
    static let maxHeight: CGFloat = 30

    static func size(scaledHeight: CGFloat) -> CGSize {
        let height = min(scaledHeight, maxHeight)
        return CGSize(width: (height * aspectRatio).rounded(), height: height)
    }
}
