// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import ImageIO
import SwiftData
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import PestoCore

private struct GatedRecognizer: TextRecognizing {
    let started: AsyncStream<Void>.Continuation
    let resume: AsyncStream<Void>
    let text: String?

    func recognize(imageData _: Data) async -> String? {
        started.yield(())
        var signal = resume.makeAsyncIterator()
        _ = await signal.next()
        return text
    }
}

private struct FixedScreener: ImageSensitivityScreening {
    let flags: Bool

    func isSensitive(imageData _: Data) async -> Bool {
        flags
    }
}

@Suite("A picture's verdict includes the secret scan (ADR 0091)", .serialized)
struct PictureVerdictTests {
    private let container: ModelContainer
    private let started = AsyncStream<Void>.makeStream()
    private let resume = AsyncStream<Void>.makeStream()
    private let service: StorageService

    init(flags: Bool = false, mode: NSFWMode = .blur, text: String? = "VISA\n4242\n4242\n4242\n4242") throws {
        container = try ModelContainerSetup.makeInMemory()
        let recognizer = GatedRecognizer(started: started.continuation, resume: resume.stream, text: text)
        service = StorageService(modelContainer: container, environment: .testing {
            $0.nsfwMode = { mode }
            $0.imageScreener = FixedScreener(flags: flags)
            $0.textRecognizer = recognizer
            $0.recognizedTexts = RecognizedTextStore(
                directory: FileManager.default.temporaryDirectory
                    .appendingPathComponent("pesto-verdict-\(UUID().uuidString)", isDirectory: true)
            )
        })
    }

    private func png() throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: Double.random(in: 0...1), green: 0.4, blue: 0.7, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            output, UTType.png.identifier as CFString, 1, nil
        ))
        try CGImageDestinationAddImage(destination, #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    /// Ingests a picture and returns the clip as it stands once the recognizer has been asked to read it.
    private func itemWhileTextIsRead() async throws -> ClipboardItem {
        let data = try png()
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        try await service.ingest(PasteboardCapture(typeIdentifier: "public.png", payload: data, contentHash: hash))
        var reading = started.stream.makeAsyncIterator()
        await reading.next()
        return try #require(try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first)
    }

    private func finishReading() async {
        resume.continuation.yield(())
        resume.continuation.finish()
        await service.waitForBackgroundWork()
    }

    @Test("a picture the screener passed stays pending until its text has been scanned for secrets")
    func whenScreenerPassesPicture_thenAnalysisStaysPendingUntilSecretScan() async throws {
        let item = try await itemWhileTextIsRead()
        #expect(item.analysisPending)
        #expect(item.sensitivityRaw == nil)
        await finishReading()
        let judged = try #require(try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first)
        #expect(!judged.analysisPending)
        #expect(judged.sensitivityRaw == SensitivityCategory.creditCard.rawValue)
    }

    @Test("a picture that waits for the secret scan does not sync yet")
    func whenPictureAwaitsSecretScan_thenSyncVerdictIsWaitForJudgment() async throws {
        let item = try await itemWhileTextIsRead()
        #expect(SyncEligibility.verdict(for: item, includeSensitive: true) == .waitForJudgment)
        await finishReading()
        let judged = try #require(try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first)
        #expect(SyncEligibility.verdict(for: judged, includeSensitive: false) == .staysHere(.sensitive))
    }

    @Test("the content filter's flag is stored as soon as the screener answers, and the picture stays pending")
    func whenScreenerFlagsPicture_thenIsNSFWIsSetBeforeTextIsRead() async throws {
        let flagged = try Self(flags: true)
        let item = try await flagged.itemWhileTextIsRead()
        #expect(item.isNSFW)
        #expect(item.analysisPending)
        await flagged.finishReading()
    }

    @Test("a verdict that arrived with the picture is not set again when its reading ends, so a later uncover stays")
    func whenAKnownVerdictIsChangedWhileTheTextIsRead_thenTheChangeStays() async throws {
        let synced = try Self(text: nil)
        let data = try synced.png()
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        try await synced.service.ingest(
            PasteboardCapture(typeIdentifier: "public.png", payload: data, contentHash: hash), knownNSFW: true
        )
        var reading = synced.started.stream.makeAsyncIterator()
        await reading.next()
        let context = ModelContext(synced.container)
        let item = try #require(try context.fetch(FetchDescriptor<ClipboardItem>()).first)
        #expect(item.isNSFW)
        item.isNSFW = false
        try context.saveOrRollback()

        await synced.finishReading()

        let judged = try #require(try ModelContext(synced.container).fetch(FetchDescriptor<ClipboardItem>()).first)
        #expect(!judged.analysisPending)
        #expect(!judged.isNSFW, "Mark as Not Sensitive from another device, arriving mid-reading, must not be undone")
    }
}

@Suite("Whether a pending picture waits for its verdict (ADR 0091)")
struct PictureWaitsForVerdictTests {
    @Test("with the filter on Show, a picture whose text will be read still waits for the secret scan")
    func whenFilterIsShowAndPictureIsPending_thenWaitsForVerdict() {
        #expect(CardConcealment.waitsForVerdict(
            type: .image, analysisPending: true, nsfwMode: .show, readsPictureText: true
        ))
    }

    @Test("with the filter on Show and no text reading, nothing in the verdict can hide the picture")
    func whenNothingIsRead_thenPictureShowsAtOnce() {
        #expect(!CardConcealment.waitsForVerdict(
            type: .image, analysisPending: true, nsfwMode: .show, readsPictureText: false
        ))
    }

    @Test("a judged picture never waits")
    func whenPictureIsJudged_thenItDoesNotWait() {
        #expect(!CardConcealment.waitsForVerdict(
            type: .image, analysisPending: false, nsfwMode: .blur, readsPictureText: true
        ))
    }
}
