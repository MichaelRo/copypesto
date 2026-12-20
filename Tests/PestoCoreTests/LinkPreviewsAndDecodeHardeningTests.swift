// SPDX-License-Identifier: MIT
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import PestoCore
@testable import PestoCoreNetworking

@Suite("Link previews and decode hardening")
struct LinkPreviewsAndDecodeHardeningTests {
    // MARK: - COR-009

    @Test("COR-009: transport failure with no remote address returns .transport instead of permanent .ssrfBlocked")
    func whenTransportErrorWithMissingRemoteAddress_thenReturnsTransport() async throws {
        let download = BoundedDownload(limit: 4096, mode: .prefixUntilHeadEnd)
        let url = try #require(URL(string: "https://example.com/offline"))
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: url)

        let outcomeTask = Task { await download.runOutcome(task) }
        try await Task.sleep(for: .milliseconds(20))

        download.recordMetrics(transactions: [(.networkLoad, nil)])
        download.urlSession(session, task: task, didCompleteWithError: URLError(.cannotFindHost))

        let outcome = await outcomeTask.value
        guard case .failure(.transport(.cannotFindHost)) = outcome else {
            Issue.record("Expected .transport(.cannotFindHost), got \(outcome)")
            return
        }
    }

    @Test("COR-009: private remote address still blocks with .ssrfBlocked even when transport errors")
    func whenPrivatePeerSeenWithTransportError_thenStillBlocksSSRF() async throws {
        let download = BoundedDownload(limit: 4096, mode: .prefixUntilHeadEnd)
        let url = try #require(URL(string: "https://example.com/rebind"))
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: url)

        let outcomeTask = Task { await download.runOutcome(task) }
        try await Task.sleep(for: .milliseconds(20))

        download.recordMetrics(transactions: [(.networkLoad, "127.0.0.1")])
        download.urlSession(session, task: task, didCompleteWithError: URLError(.cannotConnectToHost))

        let outcome = await outcomeTask.value
        guard case .failure(.ssrfBlocked) = outcome else {
            Issue.record("Expected .ssrfBlocked, got \(outcome)")
            return
        }
    }

    @Test("COR-009: successful response with missing remote address still fails closed as .ssrfBlocked")
    func whenSuccessWithoutRemoteAddress_thenFailsClosed() async throws {
        let download = BoundedDownload(limit: 4096, mode: .rejectOverLimit)
        let url = try #require(URL(string: "https://example.com/missing-ip"))
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: url)

        let outcomeTask = Task { await download.runOutcome(task) }
        try await Task.sleep(for: .milliseconds(20))

        download.recordMetrics(transactions: [(.networkLoad, nil)])
        download.urlSession(session, task: task, didCompleteWithError: nil)

        let outcome = await outcomeTask.value
        guard case .failure(.ssrfBlocked) = outcome else {
            Issue.record("Expected .ssrfBlocked, got \(outcome)")
            return
        }
    }

    // MARK: - COR-010

    @Test("COR-010: hostile unclosed meta padding parses in linear time and caps oversized titles")
    func whenHostileMetaPadding_thenExtractionIsLinearAndCapsTitleLength() {
        let small = "<meta " + String(repeating: " ", count: 4000) + "property=\"og:title\" content=\"x\""
        let large = "<meta " + String(repeating: " ", count: 16_000) + "property=\"og:title\" content=\"x\""
        let clock = ContinuousClock()

        let smallDuration = clock.measure {
            _ = URLMetadataFetcher.extractTitle(from: small)
            _ = URLMetadataFetcher.extractSiteName(from: small)
            _ = URLMetadataFetcher.extractOGImageURL(from: small)
        }
        let largeDuration = clock.measure {
            _ = URLMetadataFetcher.extractTitle(from: large)
            _ = URLMetadataFetcher.extractSiteName(from: large)
            _ = URLMetadataFetcher.extractOGImageURL(from: large)
        }

        #expect(largeDuration < .milliseconds(500))
        if smallDuration > .milliseconds(1) {
            #expect(largeDuration < smallDuration * 8)
        }

        let longTitleHTML = "<title>" + String(repeating: "A", count: 5000) + "</title>"
        let extracted = URLMetadataFetcher.extractTitle(from: longTitleHTML)
        #expect(extracted?.count == 1000)
    }

    // MARK: - COR-016

    @Test("COR-016: NAT64 evaluates embedded IPv4 address and .blocked does not permanently mark clips fetched")
    func whenNAT64AddressEvaluated_thenPublicAllowedAndPrivateBlocked() {
        #expect(!LinkPreviewEligibility.isPrivateIPAddress("64:ff9b::8.8.8.8"))
        #expect(!LinkPreviewEligibility.isPrivateIPAddress("64:ff9b::93.184.216.34"))
        #expect(LinkPreviewEligibility.isPrivateIPAddress("64:ff9b::10.0.0.1"))
        #expect(LinkPreviewEligibility.isPrivateIPAddress("64:ff9b::127.0.0.1"))
        #expect(LinkPreviewEligibility.isPrivateIPAddress("64:ff9b::192.168.1.1"))
        #expect(LinkPreviewEligibility.isPrivateIPAddress("64:ff9b:1::8.8.8.8"))

        #expect(!LinkPreviewLoader.marksClipAsFetched(after: URLMetadataFetcher.FetchError.blocked))
        #expect(!LinkPreviewLoader.marksClipAsFetched(after: URLMetadataFetcher.FetchError.transient(.timedOut)))
        #expect(LinkPreviewLoader.marksClipAsFetched(after: URLMetadataFetcher.FetchError.noMetadata))
        #expect(LinkPreviewLoader.marksClipAsFetched(after: URLMetadataFetcher.FetchError.permanentHTTP(404)))
    }

    // MARK: - COR-021

    @Test("COR-021: SVG detection succeeds when byte 512 splits a multibyte UTF-8 character")
    @MainActor
    func whenByte512SplitsUTF8Character_thenLooksLikeSVGStillTrue() {
        let prefix = "<!-- " + String(repeating: "a", count: 506) + "é" // 'é' is 2 bytes at 511..512
        let svg = prefix + " --><svg xmlns=\"http://www.w3.org/2000/svg\"></svg>"
        let data = Data(svg.utf8)
        #expect(String(bytes: data.prefix(512), encoding: .utf8) == nil)

        let earlySVG = "<svg>" + String(repeating: "a", count: 506) + "é</svg>"
        let earlyData = Data(earlySVG.utf8)
        #expect(String(bytes: earlyData.prefix(512), encoding: .utf8) == nil)
        #expect(SVGThumbnail.looksLikeSVG(earlyData))
    }

    // MARK: - COR-022

    @Test("COR-022: picture backend rate-limit and blocked outcomes trigger host cooldown")
    @MainActor
    func whenPictureBackendReportsRateLimitOrBlocked_thenHostCooldownRecorded() async throws {
        let calls = Mutex(0)
        let fetcher = URLMetadataFetcher(
            isEnabled: { true },
            linkPreviewCache: nil,
            hostInterval: .zero,
            waitForHost: { _ in }
        )
        let firstURL = try #require(URL(string: "https://cdn.example.com/a.gif"))
        let secondURL = try #require(URL(string: "https://cdn.example.com/b.gif"))

        let first = await fetcher.fetchRemotePictureOutcome(
            from: firstURL,
            mayFetch: { true },
            download: { _ in
                calls.withLock { $0 += 1 }
                return .failure(.rateLimited(statusCode: 429, retryAfter: 300))
            }
        )
        #expect(first == nil)
        #expect(calls.withLock { $0 } == 1)

        let second = await fetcher.fetchRemotePictureOutcome(
            from: secondURL,
            mayFetch: { true },
            download: { _ in
                calls.withLock { $0 += 1 }
                return .success(Data([1, 2, 3]))
            }
        )
        #expect(second == nil)
        #expect(calls.withLock { $0 } == 1, "host cooldown must skip second request after 429")
    }
}

private struct FailingSEC012Backend: MediaDecodeBackend {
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

extension CoreGlobals {
    @Suite("SEC-012 untrusted image decode fail-closed")
    struct SEC012DecodeBoundaryTests {
        private static func samplePNG() throws -> Data {
            let context = try #require(CGContext(
                data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
            let image = try #require(context.makeImage())
            let out = NSMutableData()
            let dest = try #require(CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(dest, image, nil)
            #expect(CGImageDestinationFinalize(dest))
            return out as Data
        }

        @Test("SEC-012: when decode helper fails, ingest leaves perceptualHash nil and paste writes stored type only")
        @MainActor
        func whenDecodeBackendFails_thenNoInProcessPerceptualHashOrCompanionFlavors() async throws {
            let png = try Self.samplePNG()
            let container = try ModelContainerSetup.makeInMemory()
            let service = StorageService(modelContainer: container)
            let capture = PasteboardCapture(
                typeIdentifier: NSPasteboard.PasteboardType.png.rawValue,
                payload: png,
                payloadString: nil,
                frontmostBundleID: "com.apple.Preview",
                contentHash: "sec012-png-hash"
            )
            try await MediaDecoding.$taskOverride.withValue(FailingSEC012Backend()) {
                try await service.ingest(capture)
                await service.waitForBackgroundWork()

                let context = ModelContext(container)
                let fetched = try context.fetch(FetchDescriptor<ClipboardItem>())
                let item = try #require(fetched.first)
                #expect(
                    item.perceptualHash == nil,
                    "must not fall back to in-process PerceptualHasher when helper fails"
                )

                #expect(
                    PasteFlavors.companionImageFlavors(forStoredType: "public.png", data: png).isEmpty,
                    "sync companionImageFlavors must fail closed when XPC decoder is installed"
                )
                #expect(
                    await PasteFlavors.companionImageFlavorsAsync(forStoredType: "public.png", data: png).isEmpty,
                    "async companionImageFlavorsAsync must fail closed when helper fails"
                )
                let board = NSPasteboard.withUniqueName()
                defer { board.releaseGlobally() }
                board.clearContents()
                _ = ClipPasteboardWriter.fill(board, with: item, fileURLs: [], data: png, richPayload: nil)
                let explicitTypes = board.pasteboardItems?.first?.types ?? []
                #expect(explicitTypes == [.png], "must write only the stored type when helper fails")
            }
        }
    }
}
