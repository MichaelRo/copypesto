// SPDX-License-Identifier: MIT
import AppKit
import CoreImage
import Foundation
import ImageIO
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import PestoCore
@testable import PestoCoreNetworking

@Suite("Capture, paste, links, and QR hardening")
struct CapturePasteLinksAndQRTests {
    private func renderQRPNG(message: String) throws -> Data {
        let filter = try #require(CIFilter(name: "CIQRCodeGenerator"))
        filter.setValue(Data(message.utf8), forKey: "inputMessage")
        let output = try #require(filter.outputImage)
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let padded = scaled.cropped(to: scaled.extent.insetBy(dx: -24, dy: -24))
        let cgImage = try #require(CIContext().createCGImage(padded, from: padded.extent))
        let encoded = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(encoded, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cgImage, nil)
        #expect(CGImageDestinationFinalize(dest))
        return encoded as Data
    }

    @Test("HTML-only copy reads .html once and drops oversized HTML without decoding")
    func whenHTMLCopyRead_thenSingleBoundedReadAndOversizedDropped() async {
        let board = FakePasteboard()
        let watcher = PasteboardWatcher(
            pasteboard: board,
            frontmostProvider: FakeFrontmost(bundleID: "com.apple.Safari")
        )
        let collector = CaptureCollector()
        await watcher.onCapture { collector.append($0) }

        board.write(types: [.html], data: [.html: Data("<p>Hello world</p>".utf8)])
        await watcher.tick()
        #expect(board.contentReads == 1)
        #expect(collector.first?.payloadString == "Hello world")

        let hugeHTML = Data(repeating: 0x61, count: PasteboardWatcher.maxRichTextBytes + 1)
        board.write(types: [.html], data: [.html: hugeHTML])
        await watcher.tick()
        #expect(collector.count == 1)
    }

    @Test("HTML with text and an img tag keeps the text instead of capturing image-only")
    func whenHTMLHasTextAndImage_thenCapturesTextNotImageOnly() async {
        let board = FakePasteboard()
        let watcher = PasteboardWatcher(
            pasteboard: board,
            frontmostProvider: FakeFrontmost(bundleID: "com.apple.Safari")
        )
        let collector = CaptureCollector()
        await watcher.onCapture { collector.append($0) }

        let mixed = #"<p>Read this article</p><img src="https://example.com/photo.png">"#
        board.write(types: [.html], data: [.html: Data(mixed.utf8)])
        await watcher.tick()

        let mixedCapture = collector.first
        #expect(mixedCapture?.sourceImageURL == nil)
        #expect(mixedCapture?.payloadString?.contains("Read this article") == true)

        let imageOnly = #"<img src="https://example.com/only.png">"#
        board.write(types: [.html], data: [.html: Data(imageOnly.utf8)])
        await watcher.tick()
        #expect(collector.count == 2)
        #expect(collector.all.last?.sourceImageURL?.absoluteString == "https://example.com/only.png")
    }

    @Test("unclosed style/script tags stay linear in HTMLText and HTMLMarkdown")
    func whenHTMLHasUnclosedStyleTags_thenPlainTextAndMarkdownStayLinear() {
        let small = Data((String(repeating: "<style>", count: 2000) + "<p>ok</p>").utf8)
        let large = Data((String(repeating: "<style>", count: 8000) + "<p>ok</p>").utf8)

        let textSmall = Self.fastest { _ = HTMLText.plainText(from: small) }
        let textLarge = Self.fastest { _ = HTMLText.plainText(from: large) }
        #expect(textLarge < .seconds(2))
        if textSmall > .milliseconds(1) {
            #expect(textLarge < textSmall * 10)
        }

        let mdSmall = Self.fastest { _ = HTMLMarkdown.convert(small) }
        let mdLarge = Self.fastest { _ = HTMLMarkdown.convert(large) }
        #expect(mdLarge < .seconds(2))
        if mdSmall > .milliseconds(1) {
            #expect(mdLarge < mdSmall * 10)
        }
    }

    /// One run can lose its core to another suite, which a ratio of two single runs reads as growth.
    private static func fastest(_ work: () -> Void) -> Duration {
        let clock = ContinuousClock()
        return (0..<5).map { _ in clock.measure(work) }.min() ?? .zero
    }

    @Test("adversarial classifier inputs finish quickly without backtracking stalls")
    func whenAdversarialClassifierInputs_thenClassificationFinishesPromptly() {
        let inputs = [
            "rgb(" + String(repeating: " ", count: 2000) + "1,2,3",
            String(repeating: " ", count: 2000) + "#aabbcc!",
            String(repeating: "#", count: 200) + String(repeating: " ", count: 2000) + "\n",
            "func " + String(repeating: "a", count: 2000) + "!"
        ]
        let elapsed = ContinuousClock().measure {
            for sample in inputs {
                _ = ContentClassifier.classify(text: sample)
            }
        }
        #expect(elapsed < .seconds(1))
    }

    @Test("purgeMemoryCache resumes all in-flight remote picture waiters with nil")
    @MainActor
    func whenPurgeMemoryCacheDuringRemotePictureFetch_thenWaitersResumeWithNil() async throws {
        let fetcher = URLMetadataFetcher(
            isEnabled: { true },
            linkPreviewCache: nil,
            hostInterval: .zero,
            waitForHost: { _ in }
        )
        let url = try #require(URL(string: "https://example.com/slow.gif"))
        let started = AsyncStream.makeStream(of: Void.self)
        let blocker: @Sendable (URL) async -> Data? = { _ in
            started.continuation.yield()
            try? await Task.sleep(for: .seconds(30))
            return nil
        }

        let first = Task { @MainActor in
            await fetcher.fetchRemotePicture(from: url, mayFetch: { true }, download: blocker)
        }
        let second = Task { @MainActor in
            await fetcher.fetchRemotePicture(from: url, mayFetch: { true }, download: blocker)
        }

        var iter = started.stream.makeAsyncIterator()
        _ = await iter.next()
        // Yield once so the second waiter attaches to `remoteInFlight[url]`.
        await Task.yield()

        fetcher.purgeMemoryCache()

        let resultA = await first.value
        let resultB = await second.value
        #expect(resultA == nil)
        #expect(resultB == nil)
    }

    @Test("watcher blocks copy arriving inside grace window after leaving an excluded app")
    func whenCopyArrivesRightAfterLeavingExcludedApp_thenWatcherBlocksIt() async {
        let board = FakePasteboard()
        let history = FrontmostHistory()
        let now = Date()
        history.record("com.1password.1password", at: now - 0.5, changeCount: 0)
        history.record("com.apple.Safari", at: now - 0.2, changeCount: 0)

        let frontmost = HistoryFrontmostProvider(current: "com.apple.Safari", history: history)
        let watcher = PasteboardWatcher(
            pasteboard: board,
            frontmostProvider: frontmost,
            exclusionRules: ExclusionRules()
        )
        let collector = CaptureCollector()
        await watcher.onCapture { collector.append($0) }

        board.write(types: [.string], data: [.string: Data("hunter2".utf8)])
        await watcher.tick()
        #expect(collector.isEmpty)
    }

    @Test("DoubleCopyPolicy matches plain Cmd+C using the active layout key code")
    func whenCheckingDoubleCopyKeystroke_thenMatchesConfiguredLayoutKeyCode() {
        let qwertyC = DoubleCopyPolicy.ansiKeyCodeForC
        let dvorakC: UInt16 = 31

        #expect(DoubleCopyPolicy.isCopyKeystroke(keyCode: qwertyC, modifiers: .command, copyKeyCode: qwertyC))
        #expect(DoubleCopyPolicy.isCopyKeystroke(keyCode: dvorakC, modifiers: .command, copyKeyCode: dvorakC))
        #expect(!DoubleCopyPolicy.isCopyKeystroke(keyCode: qwertyC, modifiers: .command, copyKeyCode: dvorakC))
        #expect(!DoubleCopyPolicy.isCopyKeystroke(
            keyCode: dvorakC, modifiers: [.command, .shift], copyKeyCode: dvorakC
        ))
    }

    @Test("otpauth and API-key QR codes copy as secrets and redact displaySummary")
    func whenQRCodeContainsSecret_thenCopiesAsSecretAndRedactsSummary() throws {
        let totp = try #require(
            BarcodePayload(rawValue: "otpauth://totp/Pesto:alice@example.com?secret=JBSWY3DPEHPK3PXP", kind: .qr)
        )
        #expect(totp.isOTPAuth)
        #expect(totp.copiesAsSecret)
        #expect(!totp.displaySummary.contains("JBSWY3DPEHPK3PXP"))

        let migration = try #require(
            BarcodePayload(rawValue: "otpauth-migration://offline?data=CjEKCkhlbGxvV29ybGQ", kind: .qr)
        )
        #expect(migration.isOTPAuth)
        #expect(migration.copiesAsSecret)
        #expect(!migration.displaySummary.contains("CjEK"))

        let token = "ghp_" + String(repeating: "A", count: 36)
        let apiQR = try #require(BarcodePayload(rawValue: token, kind: .qr))
        #expect(apiQR.copiesAsSecret)
        #expect(!apiQR.displaySummary.contains("ghp_"))

        let publicURL = try #require(BarcodePayload(rawValue: "https://copypesto.net/features", kind: .qr))
        #expect(!publicURL.copiesAsSecret)
        #expect(publicURL.displaySummary == "copypesto.net")
    }

    @Test("late barcode scan finishing after invalidate or clearCache never refills cache")
    func whenInvalidatedOrClearedDuringScan_thenCacheRemainsEmpty() async throws {
        try await BarcodeDetector.$taskScope.withValue(.init()) {
            guard !OCRService.isDisabled(environment: ProcessInfo.processInfo.environment) else { return }
            let qrPNG = try renderQRPNG(message: "https://copypesto.net/sec024")

            let id1 = UUID()
            _ = await BarcodeDetector.detect(id: id1, contentHash: "h1") {
                BarcodeDetector.invalidate(id: id1)
                return qrPNG
            }
            #expect(BarcodeDetector.cached(id: id1, contentHash: "h1") == nil)

            let id2 = UUID()
            _ = await BarcodeDetector.detect(id: id2, contentHash: "h2") {
                BarcodeDetector.clearCache()
                return qrPNG
            }
            #expect(BarcodeDetector.cached(id: id2, contentHash: "h2") == nil)
        }
    }

    @Test("image analysis produces a single bounded PNG reusable by BarcodeDetector")
    func whenAnalyzingImageWithOCR_thenPredecodedBoundedPNGIsReusedForBarcodes() async throws {
        guard !OCRService.isDisabled(environment: ProcessInfo.processInfo.environment) else { return }
        let qrPNG = try renderQRPNG(message: "https://copypesto.net/perf003")
        let input = IngestAnalysisInput(
            clipType: .image,
            image: qrPNG,
            text: "",
            link: nil,
            sourceURL: nil,
            readsImages: true,
            screensContent: false,
            needsPerceptualHash: false,
            knownNSFW: false,
            contentHash: "perf003-hash",
            learned: LearnedSensitivityRules()
        )
        let analysis = await StorageService.analyze(
            input,
            recognizer: OCRService(),
            screener: FixedImageScreener(result: false),
            precomputedNSFW: false
        )
        let bounded = try #require(analysis.predecodedBoundedPNG)
        let id = UUID()
        defer { BarcodeDetector.invalidate(id: id) }
        let payloads = await BarcodeDetector.detect(id: id, contentHash: "perf003-hash", boundedPNG: bounded)
        #expect(payloads.contains { $0.rawValue == "https://copypesto.net/perf003" })
    }
}

private struct HistoryFrontmostProvider: FrontmostAppProviding {
    let current: String?
    let history: FrontmostHistory

    func frontmostBundleID() async -> String? {
        current
    }

    func recentBundleIDs(within interval: TimeInterval, currentChangeCount: Int?) async -> [String] {
        history.bundleIDs(within: interval, currentChangeCount: currentChangeCount)
    }
}

private struct FixedImageScreener: ImageSensitivityScreening {
    let result: Bool
    func isSensitive(imageData _: Data) async -> Bool {
        result
    }
}
