// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Pesto
@testable import PestoCore
@testable import PestoCoreNetworking

@Suite("Sandboxed XPC media and image decoder helpers")
struct MediaHelperXPCTests {
    private static func samplePNG(width: Int = 64, height: Int = 64) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.1, green: 0.7, blue: 0.3, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let out = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        #expect(CGImageDestinationFinalize(dest))
        return out as Data
    }

    private static func samplePDF() -> Data {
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
        return Data(lines.joined(separator: "\n").utf8)
    }

    @Test("PestoImageDecoder.xpc decodes PNG, JPEG, SVG, PDF and rejects malformed data")
    func whenDecodingThroughImageDecoderXPC_thenValidPayloadsSucceedAndInvalidFailClosed() async throws {
        let client = XPCImageDecoderClient()
        let png = try Self.samplePNG()

        let thumb = try #require(await client.thumbnailPNG(from: png, maxPixel: 32))
        let dims = try #require(await client.pixelDimensions(of: thumb))
        #expect(dims.width == 32 && dims.height == 32)

        let jpeg = await client.thumbnailJPEG(from: png, maxPixel: 32, maxBytes: 16_384)
        #expect(jpeg != nil)

        let svg = Data(
            #"<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40"><rect width="40" height="40" fill="green"/></svg>"#
                .utf8
        )
        let svgPNG = try #require(await client.svgThumbnailPNG(from: svg, maxPixel: 32))
        let svgDims = try #require(await client.pixelDimensions(of: svgPNG))
        #expect(svgDims.width == 32 && svgDims.height == 32)

        let pdf = Self.samplePDF()
        #expect(await client.opensAsPDF(pdf, maxBytes: 1_000_000))
        let pdfPNG = try #require(await client.thumbnailPNG(from: pdf, maxPixel: 48))
        let pdfDims = try #require(await client.pixelDimensions(of: pdfPNG))
        #expect(pdfDims.width == 48 && pdfDims.height == 48)

        let frames = try #require(await client.screeningFrames(from: png, maxPixel: 32, maxFrames: 5))
        #expect(frames.count == 1)

        let probe = try #require(await client.ingestProbe(from: png, readingSignals: true))
        #expect(probe.pixelWidth == 64 && probe.pixelHeight == 64)
        #expect(probe.perceptualHash != nil)

        #expect(await client.thumbnailPNG(from: Data("not-an-image".utf8), maxPixel: 32) == nil)
        #expect(await client.pixelDimensions(of: Data("not-an-image".utf8)) == nil)
    }

    #if DEBUG
    @Test("PestoImageDecoder.xpc is sandboxed, cannot read user files, and cannot open outbound sockets")
    func whenProbingImageDecoderSandbox_thenFilesystemAndNetworkAreBlocked() async throws {
        let client = XPCImageDecoderClient()
        let probePath = NSHomeDirectory() + "/.ssh/id_ed25519"
        let result = try #require(await client.sandboxSelfTest(probePath: probePath))
        #expect(result.isSandboxed)
        #expect(!result.canRead)
        #expect(!result.canOpenNetwork)
    }
    #endif

    @Test("PestoMediaHelper.xpc is sandboxed, cannot read user files, and rejects SSRF addresses")
    func whenProbingMediaHelperSandbox_thenFilesystemIsBlockedAndSSRFIsRefused() async throws {
        let client = XPCMediaHelperClient()
        #if DEBUG
        let probePath = NSHomeDirectory() + "/.ssh/id_ed25519"
        let result = try #require(await client.sandboxSelfTest(probePath: probePath))
        #expect(result.isSandboxed)
        #expect(!result.canRead)
        #endif

        let loopback = try #require(URL(string: "http://127.0.0.1:8080/secret.png"))
        #expect(await client.downloadPictureOutcome(from: loopback, accept: "image/*") == .failure(.blocked))

        let metadata = try #require(URL(string: "http://169.254.169.254/latest/meta-data/"))
        do {
            _ = try await client.fetchLinkPreview(url: metadata)
            Issue.record("Expected SSRF link preview to fail closed")
        } catch {
            // Expected fail-closed error
        }

        let shareGoogle = try #require(URL(string: "https://share.google/abc123"))
        do {
            _ = try await client.fetchLinkPreview(url: shareGoogle)
            Issue.record("Expected Google host preview to be refused by PestoMediaHelper")
        } catch let fetchError as URLMetadataFetcher.FetchError {
            #expect(fetchError == .blocked)
        }
        let gstatic = try #require(URL(string: "https://encrypted-tbn0.gstatic.com/images?q=tbn:123"))
        #expect(await client.downloadPictureOutcome(from: gstatic, accept: "image/*") == .failure(.blocked))
    }

    #if DEBUG
    @Test("XPC client recovers cleanly after connection invalidation")
    func whenConnectionInvalidated_thenNextRequestRespawnsHelper() async throws {
        let client = XPCImageDecoderClient()
        let png = try Self.samplePNG()
        #expect(await client.pixelDimensions(of: png) != nil)
        await client.invalidateForTesting()
        let after = try #require(await client.pixelDimensions(of: png))
        #expect(after.width == 64 && after.height == 64)
    }
    #endif

    @Test("URLMetadataFetcher fails closed when MediaFetching backend is installed and fails")
    func whenMediaFetchingBackendFails_thenURLMetadataFetcherDoesNotFallback() async throws {
        struct FailingBackend: MediaFetchBackend {
            func fetchLinkPreview(url _: URL) async throws -> URLPreviewResult {
                throw URLError(.cannotLoadFromNetwork)
            }

            func downloadPictureOutcome(
                from _: URL, accept _: String
            ) async
            -> Result<Data?, URLMetadataFetcher.FetchError> {
                .success(nil)
            }
        }

        let previous = MediaFetching.current
        MediaFetching.install(FailingBackend())
        defer { MediaFetching.install(previous) }

        let url = try #require(URL(string: "https://example.com/test.png"))
        #expect(await URLMetadataFetcher.downloadPictureOutcome(from: url) == .success(nil))
    }

    @Test("PestoImageDecoder.xpc serves interactive thumbnailPNG concurrently alongside heavy boundedPNG")
    func whenBoundedPNGAndThumbnailRunConcurrently_thenBothSucceedPromptly() async throws {
        let client = XPCImageDecoderClient()
        let bigPNG = try Self.samplePNG(width: 1024, height: 1024)
        let smallPNG = try Self.samplePNG(width: 64, height: 64)

        async let heavy = client.boundedPNG(from: bigPNG, maxPixel: 0)
        async let fast = client.thumbnailPNG(from: smallPNG, maxPixel: 32)

        let (heavyOut, fastOut) = await (heavy, fast)
        #expect(heavyOut != nil)
        let thumb = try #require(fastOut)
        let dims = try #require(await client.pixelDimensions(of: thumb))
        #expect(dims.width == 32 && dims.height == 32)
    }
}
