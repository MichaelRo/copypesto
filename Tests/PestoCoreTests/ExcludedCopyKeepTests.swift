// SPDX-License-Identifier: MIT
import AppKit
import CoreImage
import Foundation
import ImageIO
import SwiftData
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import PestoCore

private final class NoticeCollector: Sendable {
    private let state = Mutex<[ExcludedCopyNotice?]>([])

    func record(_ notice: ExcludedCopyNotice?) {
        state.withLock { $0.append(notice) }
    }

    var latest: ExcludedCopyNotice? {
        state.withLock { $0.last.flatMap(\.self) }
    }

    var count: Int {
        state.withLock { $0.count }
    }
}

private struct NoOpRecognizer: TextRecognizing {
    func recognize(imageData _: Data) async -> String? {
        nil
    }
}

private struct SafeScreener: ImageSensitivityScreening {
    func isSensitive(imageData _: Data) async -> Bool {
        false
    }
}

@Suite("Excluded-app skip notice, one-shot keep, org.nspasteboard.source denylist, and 2FA QR masking")
struct ExcludedCopyKeepTests {
    private func makeQRPNG(_ payload: String) throws -> Data {
        let filter = try #require(CIFilter(name: "CIQRCodeGenerator"))
        filter.setValue(Data(payload.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        let scaled = try #require(filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)))
        let ctx = CIContext()
        let cg = try #require(ctx.createCGImage(scaled, from: scaled.extent))
        let out = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cg, nil)
        #expect(CGImageDestinationFinalize(dest))
        return out as Data
    }

    @Test("org.nspasteboard.source acts strictly as an additive denylist and never bypasses an excluded frontmost app")
    func whenDeclaredSourcePresent_thenDenylistOnly() async {
        let sourceType = NSPasteboard.PasteboardType(ExclusionRules.sourceBundleType)

        // 1. Excluded org.nspasteboard.source blocks even when Safari is frontmost:
        let board = FakePasteboard()
        let captures = CaptureCollector()
        let blocks = BlockCollector()
        let watcher = PasteboardWatcher(
            pasteboard: board,
            frontmostProvider: FakeFrontmost(bundleID: "com.apple.Safari"),
            exclusionRules: ExclusionRules()
        )
        await watcher.onCapture { captures.append($0) }
        await watcher.onBlocked { blocks.append($0) }
        board.write(
            types: [.string, sourceType],
            data: [.string: Data("leaked helper text".utf8), sourceType: Data("com.1password.1password".utf8)],
            strings: [.string: "leaked helper text", sourceType: "com.1password.1password"]
        )
        let notices = NoticeCollector()
        await watcher.onExcludedNotice { notices.record($0) }
        await watcher.tick()
        #expect(captures.isEmpty)
        #expect(blocks.all == [.excludedApp])
        // Blocking solely via org.nspasteboard.source must NOT emit a misleading "was in front" notice.
        #expect(notices.latest == nil)

        // 2. Non-excluded org.nspasteboard.source NEVER bypasses excluded frontmost 1Password:
        let board2 = FakePasteboard()
        let captures2 = CaptureCollector()
        let blocks2 = BlockCollector()
        let watcher2 = PasteboardWatcher(
            pasteboard: board2,
            frontmostProvider: FakeFrontmost(bundleID: "com.1password.1password"),
            exclusionRules: ExclusionRules()
        )
        await watcher2.onCapture { captures2.append($0) }
        await watcher2.onBlocked { blocks2.append($0) }
        board2.write(
            types: [.string, sourceType],
            data: [.string: Data("spoofed source".utf8), sourceType: Data("com.apple.Safari".utf8)],
            strings: [.string: "spoofed source", sourceType: "com.apple.Safari"]
        )
        await watcher2.tick()
        #expect(captures2.isEmpty)
        #expect(blocks2.all == [.excludedApp])

        // 3. org.nspasteboard.source CANNOT authorize ConcealedType during a timed allowance when Safari is frontmost:
        let until = Date.now.addingTimeInterval(900)
        let rules = ExclusionRules(temporaryAllowances: ["com.1password.1password": until])
        let reason = rules.blockReason(
            typeIdentifiers: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"],
            sources: ["com.apple.Safari"],
            declaredSource: "com.1password.1password"
        )
        #expect(reason == .concealedMarker)
    }

    @Test("active timed ExclusionAllowance marks even non-concealed copies from that password manager as concealed")
    func whenAllowanceActiveForNonConcealedCopy_thenStoredAsConcealedCredential() async throws {
        let board = FakePasteboard()
        let captures = CaptureCollector()
        let until = Date.now.addingTimeInterval(900)
        let watcher = PasteboardWatcher(
            pasteboard: board,
            frontmostProvider: FakeFrontmost(bundleID: "com.1password.1password"),
            exclusionRules: ExclusionRules(temporaryAllowances: ["com.1password.1password": until])
        )
        await watcher.onCapture { captures.append($0) }
        board.write(
            types: [.string],
            data: [.string: Data("plain note copied via Cmd+C".utf8)],
            strings: [.string: "plain note copied via Cmd+C"]
        )
        await watcher.tick()

        let capture = try #require(captures.first)
        #expect(capture.isConcealed)
        #expect(capture.concealedUntil == until)
        #expect(capture.concealedSourceBundleID == "com.1password.1password")
    }

    @Test("non-concealed copy while 1Password is frontmost emits notice and one-shot keep captures with nil source")
    func whenNonConcealedCopySkipped_thenNoticeEmitsAndOneShotKeepSucceeds() async throws {
        let board = FakePasteboard()
        let captures = CaptureCollector()
        let notices = NoticeCollector()
        let watcher = PasteboardWatcher(
            pasteboard: board,
            frontmostProvider: FakeFrontmost(bundleID: "com.1password.1password"),
            exclusionRules: ExclusionRules()
        )
        await watcher.onCapture { captures.append($0) }
        await watcher.onExcludedNotice { notices.record($0) }

        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        board.write(types: [.png], data: [.png: png])
        await watcher.tick()

        #expect(captures.isEmpty)
        let notice = try #require(notices.latest)
        #expect(notice.bundleID == "com.1password.1password")
        #expect(notice.appName == "1Password")
        #expect(notice.changeCount == board.changeCount)
        #expect(await watcher.boardHoldsUnrecordedCopy)

        let kept = await watcher.keepCurrentNonConcealedCopy(expectedChangeCount: notice.changeCount)
        #expect(kept)
        let capture = try #require(captures.first)
        #expect(capture.typeIdentifier == UTType.png.identifier)
        #expect(capture.payload == png)
        #expect(capture.frontmostBundleID == nil)
        #expect(!capture.isConcealed)
        #expect(await !watcher.boardHoldsUnrecordedCopy)
        #expect(notices.latest == nil)
    }

    @Test(
        "concealed copy never emits notice, and one-shot keep refuses moved changeCount, paused watcher, or concealed"
    )
    func whenConcealedOrMovedOrPaused_thenNoticeAndKeepRefuse() async {
        let board = FakePasteboard()
        let captures = CaptureCollector()
        let notices = NoticeCollector()
        let watcher = PasteboardWatcher(
            pasteboard: board,
            frontmostProvider: FakeFrontmost(bundleID: "com.1password.1password"),
            exclusionRules: ExclusionRules()
        )
        await watcher.onCapture { captures.append($0) }
        await watcher.onExcludedNotice { notices.record($0) }

        // Concealed copy from 1Password never emits a notice and cannot be manually kept:
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        board.write(
            types: [.string, concealed],
            data: [.string: Data("hunter2".utf8)],
            strings: [.string: "hunter2"]
        )
        await watcher.tick()
        #expect(notices.latest == nil)
        #expect(await !watcher.keepCurrentNonConcealedCopy(expectedChangeCount: board.changeCount))
        #expect(captures.isEmpty)

        // Non-concealed copy then clipboard moves: stale changeCount is refused:
        board.write(types: [.string], data: [.string: Data("a".utf8)], strings: [.string: "a"])
        await watcher.tick()
        let firstCount = board.changeCount
        board.write(types: [.string], data: [.string: Data("b".utf8)], strings: [.string: "b"])
        #expect(await !watcher.keepCurrentNonConcealedCopy(expectedChangeCount: firstCount))
        #expect(captures.isEmpty)

        // Paused watcher refuses one-shot keep:
        await watcher.pause()
        #expect(await !watcher.keepCurrentNonConcealedCopy(expectedChangeCount: board.changeCount))
        #expect(captures.isEmpty)
    }

    @Test("picture containing an otpauth:// 2FA QR code is masked as an oauthToken secret during analysis")
    func whenImageHasOTPAuthQRCode_thenAnalysisFlagsSecret() async throws {
        guard !OCRService.isDisabled(environment: ProcessInfo.processInfo.environment) else { return }
        let qrPNG = try makeQRPNG("otpauth://totp/Pesto:alice@example.com?secret=JBSWY3DPEHPK3PXP&issuer=Pesto")
        let input = IngestAnalysisInput(
            clipType: .image,
            image: qrPNG,
            text: "",
            link: nil,
            sourceURL: nil,
            readsImages: false,
            screensContent: false
        )
        let analysis = await StorageService.analyze(input, recognizer: NoOpRecognizer(), screener: SafeScreener())
        let sensitivity = try #require(analysis.sensitivity)
        #expect(sensitivity.category == .oauthToken)
        #expect(sensitivity.maskedPreview == SensitiveContentDetector.dotsOnlyMask)
        #expect(analysis.barcodes?.contains(where: \.isOTPAuth) == true)
    }

    @Test("end-to-end StorageService ingest of otpauth:// QR image masks, blocks sync, and leaves barcode cache empty")
    func whenOTPAuthQRImageIngested_thenMaskedAndBlockedFromSyncAndUncached() async throws {
        guard !OCRService.isDisabled(environment: ProcessInfo.processInfo.environment) else { return }
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing {
            $0.textRecognizer = NoOpRecognizer()
            $0.imageScreener = SafeScreener()
        })
        let qrPNG = try makeQRPNG("otpauth://totp/Pesto:bob@example.com?secret=JBSWY3DPEHPK3PXP&issuer=Pesto")
        let capture = PasteboardCapture(
            typeIdentifier: UTType.png.identifier,
            payload: qrPNG,
            payloadString: nil,
            frontmostBundleID: "com.apple.Preview",
            contentHash: "qr-ingest-hash"
        )
        try await service.ingest(capture)
        await service.waitForBackgroundWork()

        let context = ModelContext(container)
        let item = try #require(context.fetch(FetchDescriptor<ClipboardItem>()).first)
        #expect(!item.analysisPending)
        #expect(item.sensitivity == .oauthToken)
        #expect(BarcodeDetector.cached(id: item.id, contentHash: item.contentHash) == nil)
        #expect(SyncEligibility.verdict(for: item, includeSensitive: false) == .staysHere(.sensitive))
    }

    @Test("non-concealed image copied during a timed allowance stays credential, expires, and skips barcode cache")
    func whenNonConcealedImageUnderAllowanceIngested_thenStoredAsCredentialAndUncached() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing {
            $0.textRecognizer = NoOpRecognizer()
            $0.imageScreener = SafeScreener()
        })
        let qrPNG = try makeQRPNG("https://example.com/public")
        let until = Date.now.addingTimeInterval(900)
        let capture = PasteboardCapture(
            typeIdentifier: UTType.png.identifier,
            payload: qrPNG,
            payloadString: nil,
            frontmostBundleID: "com.1password.1password",
            contentHash: "allowed-img-hash",
            isConcealed: true,
            concealedUntil: until,
            concealedSourceBundleID: "com.1password.1password"
        )
        try await service.ingest(capture)
        await service.waitForBackgroundWork()

        let context = ModelContext(container)
        let item = try #require(context.fetch(FetchDescriptor<ClipboardItem>()).first)
        #expect(item.sensitivity == .credential)
        #expect(item.expiresAt != nil)
        #expect(BarcodeDetector.cached(id: item.id, contentHash: item.contentHash) == nil)
    }
}
