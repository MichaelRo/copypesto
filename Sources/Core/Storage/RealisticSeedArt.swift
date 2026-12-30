// SPDX-License-Identifier: MIT
#if DEBUG || PESTO_TEST_HOOKS
import CoreGraphics
import Foundation
import ImageIO
import Synchronization

/// Cross-platform deterministic raster artwork pool for `RealisticSeed`.
/// Renders each archetype once into a cached PNG/GIF template and stamps a unique PNG `tEXt` chunk or GIF comment
/// extension per clip index so every clip has a unique SHA-256 hash without paying per-clip CoreGraphics rasterization.
public enum RealisticSeedArt {
    private static let pngCache = Mutex<[RealisticSeed.PictureArchetype: Data]>([:])
    private static let gifCache = Mutex<[Int: Data]>([:])
    private static let ogCache = Mutex<Data?>(nil)
    private static let iconCache = Mutex<[String: Data]>([:])

    public static func pngData(for archetype: RealisticSeed.PictureArchetype, seed: Int) -> Data {
        let base = pngCache.withLock { cache -> Data in
            if let hit = cache[archetype] { return hit }
            let rendered = renderBasePNG(for: archetype)
            cache[archetype] = rendered
            return rendered
        }
        return stampPNG(base, token: "pesto-\(archetype.rawValue)-\(seed)")
    }

    public static func gifData(variant: Int, seed: Int) -> Data {
        let bucket = abs(variant) % 6
        let base = gifCache.withLock { cache -> Data in
            if let hit = cache[bucket] { return hit }
            let rendered = renderAnimatedGIF(variant: bucket)
            cache[bucket] = rendered
            return rendered
        }
        return stampGIF(base, token: "pesto-gif-\(bucket)-\(seed)")
    }

    public static func linkPreviewJPEG() -> Data {
        ogCache.withLock { cached in
            if let cached { return cached }
            let rendered = renderJPEG(width: 600, height: 315)
            cached = rendered
            return rendered
        }
    }

    public static func appIconPNG(colorHex: String, label: String) -> Data {
        let key = "\(colorHex)|\(label)"
        return iconCache.withLock { cache in
            if let hit = cache[key] { return hit }
            let rendered = renderAppIcon(colorHex: colorHex)
            cache[key] = rendered
            return rendered
        }
    }

    /// Releases cached seed templates once `RealisticSeed.install` finishes so benchmarks do not keep ~15–25 MB of
    /// dead generator PNG/GIF buffers pinned in RAM.
    public static func clearCache() {
        pngCache.withLock { $0.removeAll() }
        gifCache.withLock { $0.removeAll() }
        ogCache.withLock { $0 = nil }
        iconCache.withLock { $0.removeAll() }
    }

    private struct ArtSpec {
        let width: Int
        let height: Int
        let hasAlpha: Bool
    }

    private static func spec(for archetype: RealisticSeed.PictureArchetype) -> ArtSpec {
        switch archetype {
        case .portraitScreenshot: ArtSpec(width: 390, height: 844, hasAlpha: false)
        case .wideScreenshot: ArtSpec(width: 1280, height: 720, hasAlpha: false)
        case .ultrawideBanner: ArtSpec(width: 1680, height: 480, hasAlpha: false)
        case .photo4x3: ArtSpec(width: 960, height: 720, hasAlpha: false)
        case .tallReceiptOCR: ArtSpec(width: 420, height: 1680, hasAlpha: false)
        case .transparentLightLogo: ArtSpec(width: 512, height: 512, hasAlpha: true)
        case .transparentDarkLogo: ArtSpec(width: 512, height: 512, hasAlpha: true)
        case .tinyIcon: ArtSpec(width: 72, height: 72, hasAlpha: true)
        case .highResDesktop: ArtSpec(width: 1920, height: 1200, hasAlpha: false)
        case .secretCardPhoto: ArtSpec(width: 720, height: 480, hasAlpha: false)
        }
    }

    private static func renderBasePNG(for archetype: RealisticSeed.PictureArchetype) -> Data {
        let info = spec(for: archetype)
        guard let context = CGContext(
            data: nil, width: info.width, height: info.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return Data() }

        drawArchetype(archetype, in: context, spec: info)
        guard let image = context.makeImage() else { return Data() }
        return encodeImage(image, type: "public.png")
    }

    private static func drawArchetype(
        _ archetype: RealisticSeed.PictureArchetype,
        in context: CGContext,
        spec: ArtSpec
    ) {
        let width = spec.width
        let height = spec.height
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        if spec.hasAlpha {
            context.clear(rect)
            let isLight = archetype == .transparentLightLogo
            let shade: CGFloat = isLight ? 0.96 : 0.08
            context.setFillColor(red: shade, green: shade, blue: shade, alpha: 0.96)
            let inset = CGFloat(min(width, height)) * 0.20
            context.fillEllipse(in: rect.insetBy(dx: inset, dy: inset))
            return
        }

        let seed = archetype.rawValue + 1
        let r = 0.15 + Double((seed * 53) % 70) / 100.0
        let g = 0.25 + Double((seed * 37) % 60) / 100.0
        let b = 0.20 + Double((seed * 71) % 65) / 100.0
        context.setFillColor(red: r, green: g, blue: b, alpha: 1)
        context.fill(rect)

        // Draw crisp bands & stripes so image thumbnails have realistic edge detail and non-trivial PNG size.
        let stripeCount = 12
        for step in 0..<stripeCount {
            let y = CGFloat(step) * CGFloat(height) / CGFloat(stripeCount)
            let alpha = 0.14 + Double(step % 4) * 0.08
            context.setFillColor(red: 0.95, green: 0.92, blue: 0.84, alpha: alpha)
            let xPos = CGFloat(step * 19 % max(1, width / 2))
            context.fill(CGRect(x: xPos, y: y, width: CGFloat(width) * 0.55, height: 18))
        }
        context.setFillColor(red: 0.12, green: 0.22, blue: 0.16, alpha: 0.85)
        let card = CGRect(
            x: CGFloat(width) * 0.1, y: CGFloat(height) * 0.2,
            width: CGFloat(width) * 0.8, height: CGFloat(height) * 0.55
        )
        context.fill(card)
    }

    private static func renderAnimatedGIF(variant: Int) -> Data {
        let frames = 20
        let width = variant.isMultiple(of: 2) ? 320 : 420
        let height = variant.isMultiple(of: 2) ? 214 : 280
        let output = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(output, "com.compuserve.gif" as CFString, frames, nil) else {
            return Data()
        }
        let loopProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary
        CGImageDestinationSetProperties(dest, loopProps)
        let frameProps = [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: 0.06]
        ] as CFDictionary

        for step in 0..<frames {
            guard let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { continue }
            let phase = Double(step) / Double(frames)
            ctx.setFillColor(
                red: 0.16 + 0.12 * Double(variant),
                green: 0.42 + 0.18 * sin(phase * .pi * 2),
                blue: 0.28 + 0.15 * cos(phase * .pi * 2),
                alpha: 1
            )
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let orbX = CGFloat(width) * (0.15 + 0.65 * phase)
            let orbY = CGFloat(height) * (0.35 + 0.25 * sin(phase * .pi * 2))
            ctx.setFillColor(red: 0.97, green: 0.94, blue: 0.84, alpha: 1)
            ctx.fillEllipse(in: CGRect(x: orbX, y: orbY, width: 52, height: 52))
            if let img = ctx.makeImage() {
                CGImageDestinationAddImage(dest, img, frameProps)
            }
        }
        guard CGImageDestinationFinalize(dest) else { return Data() }
        return output as Data
    }

    private static func renderJPEG(width: Int, height: Int) -> Data {
        guard let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return Data() }
        ctx.setFillColor(red: 0.19, green: 0.48, blue: 0.30, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(red: 0.96, green: 0.93, blue: 0.82, alpha: 1)
        ctx.fillEllipse(in: CGRect(x: width / 3, y: height / 5, width: height * 3 / 5, height: height * 3 / 5))
        guard let img = ctx.makeImage() else { return Data() }
        return encodeImage(img, type: "public.jpeg")
    }

    private static func renderAppIcon(colorHex: String) -> Data {
        let side = 32
        let parsed = HexColorParser.parse(colorHex)
        guard let ctx = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return Data() }
        ctx.clear(CGRect(x: 0, y: 0, width: side, height: side))
        let box = CGRect(x: 1, y: 1, width: side - 2, height: side - 2)
        let path = CGPath(roundedRect: box, cornerWidth: 7, cornerHeight: 7, transform: nil)
        ctx.addPath(path)
        ctx.setFillColor(red: parsed?.red ?? 0.3, green: parsed?.green ?? 0.5, blue: parsed?.blue ?? 0.4, alpha: 1)
        ctx.fillPath()
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 0.92)
        ctx.fillEllipse(in: CGRect(x: 9, y: 9, width: 14, height: 14))
        guard let img = ctx.makeImage() else { return Data() }
        return encodeImage(img, type: "public.png")
    }

    private static func encodeImage(_ image: CGImage, type: String) -> Data {
        let output = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(output, type as CFString, 1, nil) else { return Data() }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return Data() }
        return output as Data
    }

    /// Inserts a standards-compliant PNG `tEXt` chunk right before the 12-byte `IEND` chunk.
    private static func stampPNG(_ png: Data, token: String) -> Data {
        guard png.count > 12 else { return png }
        let payload = Data("Comment\0\(token)".utf8)
        let type = Data("tEXt".utf8)
        var chunk = Data()
        var length = UInt32(payload.count).bigEndian
        chunk.append(Data(bytes: &length, count: 4))
        chunk.append(type)
        chunk.append(payload)
        var crc = crc32(type + payload).bigEndian
        chunk.append(Data(bytes: &crc, count: 4))

        let split = png.count - 12
        var stamped = Data(capacity: png.count + chunk.count)
        stamped.append(png[..<split])
        stamped.append(chunk)
        stamped.append(png[split...])
        return stamped
    }

    /// Inserts a GIF89a Comment Extension block right before the `0x3B` trailer byte.
    private static func stampGIF(_ gif: Data, token: String) -> Data {
        guard gif.count > 2, gif.last == 0x3B else { return gif }
        let text = Data(token.utf8.prefix(250))
        var block = Data([0x21, 0xFE, UInt8(text.count)])
        block.append(text)
        block.append(0x00)
        var stamped = Data(capacity: gif.count + block.count)
        stamped.append(gif.dropLast())
        stamped.append(block)
        stamped.append(0x3B)
        return stamped
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB8_8320 : (crc >> 1)
            }
        }
        return ~crc
    }
}
#endif
