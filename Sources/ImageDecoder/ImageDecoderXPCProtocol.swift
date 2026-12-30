// SPDX-License-Identifier: MIT
import Foundation

@objc(ImageDecoderXPCProtocol)
protocol ImageDecoderXPCProtocol {
    func thumbnailPNG(data: Data, maxPixel: Int, reply: @escaping (Data?) -> Void)
    func thumbnailJPEG(data: Data, maxPixel: Int, maxBytes: Int, reply: @escaping (Data?) -> Void)
    func snapshotThumbnail(
        data: Data, maxPixel: Int, maxBytes: Int, keepsTransparency: Bool, reply: @escaping (Data?) -> Void
    )
    func animatedGIF(data: Data, maxPixel: Int, maxFrames: Int, reply: @escaping (Data?) -> Void)
    func boundedAnimatedGIF(data: Data, maxBytes: Int, tiers: [Int], reply: @escaping (Data?) -> Void)
    func svgThumbnailPNG(data: Data, maxPixel: Int, reply: @escaping (Data?) -> Void)
    func pixelDimensions(data: Data, reply: @escaping (Int, Int, Bool) -> Void)
    func opensAsPDF(data: Data, maxBytes: Int, reply: @escaping (Bool) -> Void)
    func boundedPNG(data: Data, maxPixel: Int, reply: @escaping (Data?) -> Void)
    func pictureSignals(data: Data, reply: @escaping (Bool, String?, Bool, Int) -> Void)
    func screeningFrames(data: Data, maxPixel: Int, maxFrames: Int, reply: @escaping (Data?) -> Void)
    func ingestProbe(data: Data, readingSignals: Bool, reply: @escaping (Data?) -> Void)
    func dragExportPicture(
        data: Data,
        storedUTI: String,
        stripMetadata: Bool,
        reply: @escaping (Data?, String?) -> Void
    )
    #if DEBUG
    func sandboxSelfTest(probePath: String, reply: @escaping (Bool, Bool, Bool) -> Void)
    #endif
}
