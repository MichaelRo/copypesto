// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import PestoCore
@testable import PestoCoreNetworking

@Suite("Untrusted image and PDF decoding bounds")
struct UntrustedDecodeHardeningTests {
    private static func solidPNG(width: Int, height: Int) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.3, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let output = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        #expect(CGImageDestinationFinalize(dest))
        return output as Data
    }

    @Test("PerceptualHasher.pixelDigest rejects images whose header exceeds maxDecodedPixels without decoding")
    func whenHeaderExceedsMaxPixels_thenPixelDigestReturnsNil() throws {
        // 5100 x 5100 = 26.01M pixels > 24 * 1,048,576 (ImageDownsampler.maxDecodedPixels = 25,165,824)
        let oversized = try Self.solidPNG(width: 5100, height: 5100)
        let dims = ImageDownsampler.pixelDimensions(of: oversized)
        #expect(dims?.width == 5100 && dims?.height == 5100)
        #expect(PerceptualHasher.pixelDigest(imageData: oversized) == nil)
    }

    @Test("ImageDownsampler.boundedImage fails closed when header dimensions are missing")
    func whenHeaderDimensionsAreMissing_thenBoundedImageReturnsNil() throws {
        let source = try #require(CGImageSourceCreateWithData(Data("not-an-image".utf8) as CFData, nil))
        #expect(ImageDownsampler.boundedImage(from: source) == nil)
    }

    @Test("ImageDownsampler.thumbnailPNG rejects PDFs larger than maxPDFBytes")
    func whenPDFExceedsMaxBytes_thenThumbnailPNGReturnsNil() {
        var oversizedPDF = Data("%PDF-1.4\n".utf8)
        oversizedPDF.append(Data(repeating: 0x20, count: 16 * 1024 * 1024))
        #expect(ImageDownsampler.thumbnailPNG(from: oversizedPDF, maxPixel: 256) == nil)
    }

    @Test("ImageDownsampler.opensAsPDF rejects payloads larger than maxPayloadBytes")
    func whenPDFExceedsCollectionMaxPayload_thenOpensAsPDFIsFalse() {
        var oversizedPDF = Data("%PDF-1.4\n".utf8)
        oversizedPDF.append(Data(repeating: 0x20, count: CollectionFilePolicy.maxPayloadBytes))
        #expect(!ImageDownsampler.opensAsPDF(oversizedPDF, maxBytes: CollectionFilePolicy.maxPayloadBytes))
    }

    @Test("ImageDownsampler.thumbnailPNG handles valid minimal PDF within bounds")
    func whenValidSmallPDF_thenThumbnailPNGSucceeds() {
        let lines = [
            "%PDF-1.4",
            "1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj",
            "2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj",
            "3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] >> endobj",
            "xref",
            "0 4",
            "0000000000 65535 f ",
            "0000000009 00000 n ",
            "0000000058 00000 n ",
            "0000000115 00000 n ",
            "trailer << /Size 4 /Root 1 0 R >>",
            "startxref",
            "190",
            "%%EOF"
        ]
        let pdf = Data(lines.joined(separator: "\n").utf8)
        let png = ImageDownsampler.thumbnailPNG(from: pdf, maxPixel: 128)
        #expect(png != nil)
    }

    @Test("OCRService and BarcodeDetector route through MediaDecoding backend and fail closed when it returns nil")
    func whenMediaDecodingReturnsNil_thenOCRAndBarcodeFailClosed() async throws {
        struct FailingDecodeBackend: MediaDecodeBackend {
            func thumbnailPNG(from _: Data, maxPixel _: Int) async -> Data? {
                nil
            }

            func thumbnailJPEG(from _: Data, maxPixel _: Int, maxBytes _: Int) async -> Data? {
                nil
            }

            func snapshotThumbnail(
                from _: Data, maxPixel _: Int, maxBytes _: Int, keepsTransparency _: Bool
            ) async
            -> Data? {
                nil
            }

            func animatedGIF(from _: Data, maxPixel _: Int, maxFrames _: Int) async -> Data? {
                nil
            }

            func svgThumbnailPNG(from _: Data, maxPixel _: Int) async -> Data? {
                nil
            }

            func pixelDimensions(of _: Data) async -> (width: Int, height: Int)? {
                nil
            }

            func opensAsPDF(_: Data, maxBytes _: Int) async -> Bool {
                false
            }

            func boundedPNG(from _: Data, maxPixel _: Int) async -> Data? {
                nil
            }

            func pictureSignals(from _: Data) async -> PictureSignals? {
                nil
            }

            func screeningFrames(from _: Data, maxPixel _: Int, maxFrames _: Int) async -> [Data]? {
                nil
            }

            func ingestProbe(from _: Data, readingSignals _: Bool) async -> MediaIngestProbe? {
                nil
            }
        }

        let previous = MediaDecoding.current
        MediaDecoding.install(FailingDecodeBackend())
        defer { MediaDecoding.install(previous) }

        let sample = try Self.solidPNG(width: 16, height: 16)
        #expect(await OCRService().recognize(imageData: sample) == nil)
        #expect(await BarcodeDetector.detect(in: sample).isEmpty)
    }

    @Test(
        "processOGImageData and WidgetSnapshotSelection.snapshotAsync route through MediaDecodeBackend and fail closed"
    )
    func whenDecodeBackendFails_thenOGImageAndWidgetThumbnailsFailClosed() async throws {
        struct FailingDecodeBackend: MediaDecodeBackend {
            func thumbnailPNG(from _: Data, maxPixel _: Int) async -> Data? {
                nil
            }

            func thumbnailJPEG(from _: Data, maxPixel _: Int, maxBytes _: Int) async -> Data? {
                nil
            }

            func snapshotThumbnail(
                from _: Data, maxPixel _: Int, maxBytes _: Int, keepsTransparency _: Bool
            ) async
            -> Data? {
                nil
            }

            func animatedGIF(from _: Data, maxPixel _: Int, maxFrames _: Int) async -> Data? {
                nil
            }

            func svgThumbnailPNG(from _: Data, maxPixel _: Int) async -> Data? {
                nil
            }

            func pixelDimensions(of _: Data) async -> (width: Int, height: Int)? {
                nil
            }

            func opensAsPDF(_: Data, maxBytes _: Int) async -> Bool {
                false
            }

            func boundedPNG(from _: Data, maxPixel _: Int) async -> Data? {
                nil
            }

            func pictureSignals(from _: Data) async -> PictureSignals? {
                nil
            }

            func screeningFrames(from _: Data, maxPixel _: Int, maxFrames _: Int) async -> [Data]? {
                nil
            }

            func ingestProbe(from _: Data, readingSignals _: Bool) async -> MediaIngestProbe? {
                nil
            }
        }

        let failing = FailingDecodeBackend()
        let sample = try Self.solidPNG(width: 16, height: 16)
        #expect(await URLMetadataFetcher.processOGImageData(sample, decoder: failing) == nil)

        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let sealed = try BlobEncryption().encrypt(sample)
        let blob = ClipboardBlob(encryptedData: sealed.ciphertext, nonceData: sealed.nonce, mimeType: "public.png")
        let item = ClipboardItem(
            type: .image, previewText: "pic.png", contentHash: "h-\(UUID().uuidString)", byteSize: sample.count,
            deviceID: "t", sequenceNumber: 1
        )
        item.blob = blob
        context.insert(item)
        try context.save()
        let theme = WidgetSnapshot.Theme(
            lightGround: "FFFFFF", darkGround: "1C211E", lightAccent: "2F8B4C", darkAccent: "2F8B4C"
        )
        let snapshot = try await WidgetSnapshotSelection.snapshotAsync(
            in: container, now: .now, theme: theme, lockedCollections: [], decoder: failing, source: { _ in "Notes" }
        )
        #expect(snapshot.clips.count == 1 && snapshot.thumbnails.isEmpty)
        #expect(snapshot.clips.first.flatMap { snapshot.thumbnail(for: $0) } == nil)
    }

    @Test("LinkPreviewEligibility and BoundedDownload reject private peer IPv4/IPv6 addresses")
    func whenPeerAddressIsPrivate_thenSSRFCheckBlocksIt() {
        let blocked = [
            "127.0.0.1", "10.0.0.1", "172.16.0.1", "192.168.1.1", "169.254.169.254",
            "100.64.0.1", "192.0.0.1", "198.18.0.1", "224.0.0.1", "240.0.0.1",
            "::1", "[fe80::1%en0]", "fec0::1", "fc00::1", "fd12:3456::1", "64:ff9b::127.0.0.1",
            "64:ff9b:1::1", "2002:7f00:0001::", "2001:0000::1", "::ffff:127.0.0.1", "::ffff:0:127.0.0.1",
            "ff02::1"
        ]
        for address in blocked {
            #expect(LinkPreviewEligibility.isPrivateIPAddress(address), "Expected blocked: \(address)")
            #expect(BoundedDownload.hasPrivateRemoteAddress(in: [address]))
        }

        let allowed = ["93.184.216.34", "1.1.1.1", "2606:4700:4700::1111"]
        for address in allowed {
            #expect(!LinkPreviewEligibility.isPrivateIPAddress(address), "Expected allowed: \(address)")
            #expect(!BoundedDownload.hasPrivateRemoteAddress(in: [address]))
        }
        #expect(!BoundedDownload.hasPrivateRemoteAddress(in: [nil, ""]))
        #expect(BoundedDownload.hasPrivateRemoteAddress(in: ["93.184.216.34", "127.0.0.1"]))

        #expect(BoundedDownload.shouldBlock(transactions: [(.networkLoad, nil)]))
        #expect(BoundedDownload.shouldBlock(transactions: [(.networkLoad, "")]))
        #expect(!BoundedDownload.shouldBlock(transactions: [(.networkLoad, "93.184.216.34")]))
        #expect(BoundedDownload.shouldBlock(transactions: [
            (.networkLoad, "93.184.216.34"),
            (.networkLoad, "127.0.0.1")
        ]))
        #expect(!BoundedDownload.shouldBlock(transactions: [(.unknown, nil)]))
    }
}

extension CoreGlobals {
    @Suite("BarcodeDetector cache eviction")
    struct BarcodeDetectorCacheTests {
        @Test("BarcodeDetector invalidate and clearCache evict cached entries")
        func whenBarcodeCacheInvalidated_thenCachedEntriesRemoved() async {
            let id1 = UUID()
            let id2 = UUID()
            let data = Data("not-an-image".utf8)
            _ = await BarcodeDetector.detect(id: id1, contentHash: "h1", imageData: { data })
            _ = await BarcodeDetector.detect(id: id2, contentHash: "h2", imageData: { data })
            #expect(BarcodeDetector.cached(id: id1, contentHash: "h1") != nil)
            #expect(BarcodeDetector.cached(id: id2, contentHash: "h2") != nil)

            BarcodeDetector.invalidate(id: id1)
            #expect(BarcodeDetector.cached(id: id1, contentHash: "h1") == nil)
            #expect(BarcodeDetector.cached(id: id2, contentHash: "h2") != nil)

            BarcodeDetector.clearCache()
            #expect(BarcodeDetector.cached(id: id2, contentHash: "h2") == nil)
        }
    }
}
