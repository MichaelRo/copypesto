// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
#endif
import CoreGraphics
import Foundation
import ImageIO

/// Pictures for cards, decoded before the card is drawn. An `NSImage` made from data decodes on its first draw, on the
/// main thread, in the middle of the scroll that brought the card into view; this decodes off it and hands back a
/// bitmap that is ready to draw.
enum PreparedImage {
    #if os(macOS)
    static func image(from data: Data, animated: Bool = false) async -> NSImage? {
        if animated { return NSImage(data: data) }
        guard let bitmap = await Task.detached(priority: .userInitiated, operation: { decode(data) }).value else {
            return nil
        }
        return NSImage(cgImage: bitmap, size: NSSize(width: bitmap.width, height: bitmap.height))
    }

    static func imageAndBackdrop(
        from data: Data,
        animated: Bool = false,
        includeBackdrop: Bool
    ) async
    -> (image: NSImage, backdrop: NSImage?)? {
        if animated {
            guard let image = NSImage(data: data) else { return nil }
            let backdropCG: CGImage? = includeBackdrop
                ? await Task.detached(priority: .userInitiated) {
                    decode(data).flatMap { Self.makeBackdrop(from: $0) }
                }.value
                : nil
            let backdrop = backdropCG.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
            return (image, backdrop)
        }
        let decoded: (bitmap: CGImage, backdrop: CGImage?)? = await Task.detached(priority: .userInitiated) {
            guard let bitmap = decode(data) else { return nil }
            let backdrop = includeBackdrop ? makeBackdrop(from: bitmap) : nil
            return (bitmap, backdrop)
        }.value
        guard let decoded else { return nil }
        let image = NSImage(
            cgImage: decoded.bitmap,
            size: NSSize(width: decoded.bitmap.width, height: decoded.bitmap.height)
        )
        let backdrop = decoded.backdrop.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        return (image, backdrop)
    }
    #endif

    nonisolated static func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(
            data as CFData,
            [kCGImageSourceShouldCache: false] as CFDictionary
        ) else { return nil }
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        return CGImageSourceCreateImageAtIndex(source, 0, options)
    }

    /// Downscales a decoded image into a tiny 12×12 RGBA8 bitmap so `.fit` picture cards draw a soft ambient backdrop
    /// via GPU bilinear scaling with zero live CoreAnimation Gaussian blur passes per frame.
    nonisolated static func makeBackdrop(from image: CGImage, maxEdge: Int = 12) -> CGImage? {
        guard image.width > 0, image.height > 0, maxEdge > 0 else { return nil }
        let aspect = Double(image.width) / Double(image.height)
        let width: Int
        let height: Int
        if aspect >= 1 {
            width = maxEdge
            height = max(2, Int((Double(maxEdge) / aspect).rounded()))
        } else {
            height = maxEdge
            width = max(2, Int((Double(maxEdge) * aspect).rounded()))
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }
}
