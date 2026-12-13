// SPDX-License-Identifier: MIT
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import SwiftData
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import PestoCore

private final class FakeScreener: ImageSensitivityScreening {
    private let verdict = Mutex(false)
    private let calls = Mutex(0)

    func say(_ value: Bool) {
        verdict.withLock { $0 = value }
    }

    func resetCalls() {
        calls.withLock { $0 = 0 }
    }

    var callCount: Int {
        calls.withLock { $0 }
    }

    func isSensitive(imageData _: Data) async -> Bool {
        calls.withLock { $0 += 1 }
        return verdict.withLock { $0 }
    }
}

private final class ModeHolder: @unchecked Sendable {
    private let mode = Mutex(NSFWMode.blur)

    func get() -> NSFWMode {
        mode.withLock { $0 }
    }

    func set(_ value: NSFWMode) {
        mode.withLock { $0 = value }
    }
}

private struct VerdictScreener: ImageSensitivityScreening {
    let result: ImageScreeningVerdict
    var onVerdict: @Sendable () -> Void = {}

    func isSensitive(imageData _: Data) async -> Bool {
        result == .sensitive
    }

    func verdict(imageData _: Data) async -> ImageScreeningVerdict {
        onVerdict()
        return result
    }
}

private struct PausedScreener: ImageSensitivityScreening {
    let started: AsyncStream<Void>.Continuation
    let resume: AsyncStream<Void>

    func isSensitive(imageData _: Data) async -> Bool {
        false
    }

    func verdict(imageData _: Data) async -> ImageScreeningVerdict {
        started.yield(())
        var signal = resume.makeAsyncIterator()
        return await signal.next() == nil ? .unavailable : .permitted
    }
}

@Suite("StorageService image screening", .serialized)
struct StorageServiceImageScreeningTests {
    private let container: ModelContainer
    private let service: StorageService
    private let screener = FakeScreener()
    private let mode = ModeHolder()
    private let recognizedTexts = RecognizedTextStore(
        directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-test-recognized-text-\(UUID().uuidString)", isDirectory: true)
    )

    init() async throws {
        container = try ModelContainerSetup.makeInMemory()
        let screener = screener
        let mode = mode
        let recognizedTexts = recognizedTexts
        service = StorageService(modelContainer: container, environment: .testing {
            $0.imageScreener = screener
            $0.nsfwMode = { mode.get() }
            $0.recognizedTexts = recognizedTexts
        })
    }

    private func png(seed: Int? = nil) throws -> Data {
        let size = seed == nil ? 8 : 32
        let context = try #require(CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        if let seed {
            context.setFillColor(CGColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
            context.setFillColor(CGColor(red: 0.95, green: 0.95, blue: 0.95, alpha: 1))
            for bit in 0..<6 where (seed >> bit) & 1 == 1 {
                let col = bit % 3
                let row = bit / 3
                context.fill(CGRect(x: col * 10 + 1, y: row * 14 + 2, width: 8, height: 10))
            }
        } else {
            context.setFillColor(CGColor(red: Double.random(in: 0...1), green: 0.4, blue: 0.7, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        }
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            output,
            UTType.png.identifier as CFString,
            1,
            nil
        ))
        try CGImageDestinationAddImage(destination, #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    private func capture(_ data: Data, sourceImageURL: URL? = nil) -> PasteboardCapture {
        PasteboardCapture(
            typeIdentifier: "public.png", payload: data, payloadString: nil,
            contentHash: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
            sourceImageURL: sourceImageURL
        )
    }

    private func withMode(_ mode: NSFWMode, _ body: () async throws -> Void) async rethrows {
        self.mode.set(mode)
        try await body()
    }

    private func items() throws -> [ClipboardItem] {
        try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
    }

    @Test("Clear Everything discards an intake waiting for strict screening", arguments: [false, true])
    func whenWipingDuringStrictScreening_thenPendingMediaDoesNotReturn(fromSync: Bool) async throws {
        let started = AsyncStream<Void>.makeStream()
        let resume = AsyncStream<Void>.makeStream()
        let strict = StorageService(modelContainer: container, environment: .testing {
            $0.skipSensitiveMedia = { true }
            $0.imageScreener = PausedScreener(started: started.continuation, resume: resume.stream)
        })
        let incoming = try capture(png())
        let syncItem = SyncItemRecord(
            id: UUID(), plainHash: incoming.contentHash, mimeType: incoming.typeIdentifier, timestamp: .now
        )
        let record = try SyncRecord(
            kind: .item, sequence: 1, stamp: SyncStamp(wallMillis: 1, counter: 0, deviceID: "peer"),
            metadata: SyncRecord.encode(syncItem), payload: incoming.payload
        )
        let intake = Task {
            if fromSync {
                _ = try await strict.applySync([record])
            } else {
                try await strict.ingest(incoming)
            }
        }
        var screening = started.stream.makeAsyncIterator()
        await screening.next()
        _ = try await strict.clearEverything()
        resume.continuation.yield(())
        resume.continuation.finish()
        started.continuation.finish()
        do {
            try await intake.value
        } catch is CancellationError {
            // The wipe invalidated this intake.
        }
        #expect(try items().isEmpty)
    }

    @Test("strict screening skips an unverifiable picture before it creates a clip")
    func whenStrictScreeningHasNoVerdict_thenItDoesNotSave() async throws {
        let strict = StorageService(modelContainer: container, environment: .testing {
            $0.skipSensitiveMedia = { true }
            $0.imageScreener = FakeScreener()
        })
        await #expect(throws: MediaAdmissionError.unavailable) {
            try await strict.ingest(capture(png()))
        }
        #expect(try items().isEmpty)
    }

    @Test(
        "strict screening decides before both local capture and inbound sync",
        arguments: [ImageScreeningVerdict.permitted, .sensitive, .unavailable]
    )
    func whenStrictModeScreens_thenOnlyVerifiedMediaEntersHistory(verdict: ImageScreeningVerdict) async throws {
        let environment = StorageEnvironment.testing {
            $0.skipSensitiveMedia = { true }
            $0.imageScreener = VerdictScreener(result: verdict)
        }
        let strict = StorageService(modelContainer: container, environment: environment)
        let input = try capture(png())
        if verdict == .permitted {
            try await strict.ingest(input)
            #expect(try items().count == 1)
        } else {
            let error: MediaAdmissionError = verdict == .sensitive ? .sensitive : .unavailable
            await #expect(throws: error) { try await strict.ingest(input) }
            #expect(try items().isEmpty)
        }

        let remote = SyncItemRecord(
            id: UUID(), plainHash: input.contentHash, mimeType: input.typeIdentifier, timestamp: .now
        )
        let record = try SyncRecord(
            kind: .item, sequence: 1, stamp: SyncStamp(wallMillis: 1, counter: 0, deviceID: "peer"),
            metadata: SyncRecord.encode(remote), payload: input.payload
        )
        let receiver = try ModelContainerSetup.makeInMemory()
        let remoteService = StorageService(modelContainer: receiver, environment: environment)
        let summary = try await remoteService.applySync([record])
        let arrived = try ModelContext(receiver).fetch(FetchDescriptor<ClipboardItem>())
        if verdict == .permitted {
            #expect(summary.added == 1)
            #expect(arrived.count == 1)
        } else {
            #expect(summary.ignored == 1)
            #expect(arrived.isEmpty)
        }
    }

    @Test("a deleted inbound image replay does not run on-device screening")
    func whenAnInboundImageIsAlreadyDeleted_thenItDoesNotRunTheModel() async throws {
        let calls = Mutex(0)
        let strict = StorageService(modelContainer: container, environment: .testing {
            $0.skipSensitiveMedia = { true }
            $0.imageScreener = VerdictScreener(result: .permitted) { calls.withLock { $0 += 1 } }
        })
        let input = try capture(png())
        let id = UUID()
        let item = SyncItemRecord(id: id, plainHash: input.contentHash, mimeType: input.typeIdentifier, timestamp: .now)
        let deletion = SyncTombstoneRecord(id: id, kind: .item, plainHash: input.contentHash)
        _ = try await strict.applySync([SyncRecord(
            kind: .tombstone, sequence: 2, stamp: SyncStamp(wallMillis: 2, counter: 0, deviceID: "peer"),
            metadata: SyncRecord.encode(deletion)
        )])
        let summary = try await strict.applySync([SyncRecord(
            kind: .item, sequence: 1, stamp: SyncStamp(wallMillis: 1, counter: 0, deviceID: "peer"),
            metadata: SyncRecord.encode(item), payload: input.payload
        )])

        #expect(summary.ignored == 1)
        #expect(calls.withLock { $0 } == 0)
        #expect(try items().isEmpty)
    }

    @Test("a browser copy containing only an image address screens the fetched image")
    func whenBrowserSuppliesOnlyTheSource_thenStrictScreeningChecksTheFetchedImage() async throws {
        let picture = try png()
        let strict = StorageService(modelContainer: container, environment: .testing {
            $0.skipSensitiveMedia = { true }
            $0.imageScreener = VerdictScreener(result: .permitted)
            $0.remoteGIFFetcher = { _ in picture }
        })
        let url = try #require(URL(string: "https://example.com/fixture.png"))
        try await strict.ingest(capture(Data(), sourceImageURL: url))
        #expect(try items().first?.blob?.decryptedData() == picture)
    }

    @Test("an image the screener calls sensitive is flagged at ingest")
    func whenScreenerSaysSensitive_thenFlagged() async throws {
        screener.say(true)
        try await withMode(.blur) { try await service.ingest(capture(png()))
            await service.waitForBackgroundWork()
        }
        #expect(try items().first?.isNSFW == true)
    }

    @Test("an image the screener passes is not flagged")
    func whenScreenerSaysFine_thenNotFlagged() async throws {
        screener.say(false)
        try await withMode(.blur) { try await service.ingest(capture(png()))
            await service.waitForBackgroundWork()
        }
        #expect(try items().first?.isNSFW == false)
    }

    @Test("with the filter off, images are not screened at all")
    func whenFilterOff_thenNotScreened() async throws {
        screener.say(true)
        try await withMode(.show) { try await service.ingest(capture(png()))
            await service.waitForBackgroundWork()
        }
        #expect(try items().first?.isNSFW == false)
    }

    @Test("turning the filter on can flag images captured earlier")
    func whenRescanned_thenEarlierImagesFlagged() async throws {
        screener.say(false)
        try await withMode(.show) { try await service.ingest(capture(png()))
            await service.waitForBackgroundWork()
        }
        screener.say(true)

        #expect(try await service.rescanNSFWImages() == 1)
        #expect(try items().first?.isNSFW == true)
    }

    @Test("rescanning returns the total count of sensitive clips, including already-flagged ones and links")
    func whenRescannedAgain_thenTotalSensitiveCountReturned() async throws {
        screener.say(true)
        try await withMode(.blur) {
            try await service.ingest(capture(png()))
            let urlText = "https://www.pornhub.com/view_video.php?viewkey=123"
            let urlData = Data(urlText.utf8)
            try await service.ingest(PasteboardCapture(
                typeIdentifier: "public.utf8-plain-text", payload: urlData, payloadString: urlText,
                contentHash: SHA256.hash(data: urlData).map { String(format: "%02x", $0) }.joined()
            ))
            await service.waitForBackgroundWork()
        }

        #expect(try await service.rescanNSFWImages() == 2)
    }

    @Test("an image copied from an explicit source URL is flagged even if screener passes")
    func whenImageFromExplicitSourceURL_thenFlaggedEvenIfScreenerPasses() async throws {
        screener.say(false)
        let sourceURL = try #require(URL(string: "https://www.pornhub.com/media/preview.jpg"))
        try await withMode(.blur) {
            try await service.ingest(capture(png(), sourceImageURL: sourceURL))
            await service.waitForBackgroundWork()
        }
        #expect(try items().first?.isNSFW == true)
    }

    @Test("rescanning flags an image with explicit recognized text even if screener passes")
    func whenRescanningImageWithExplicitText_thenFlagged() async throws {
        screener.say(false)
        try await withMode(.show) {
            try await service.ingest(capture(png()))
            await service.waitForBackgroundWork()
        }
        let item = try #require(items().first)
        #expect(item.isNSFW == false)

        try recognizedTexts.save("Explicit NSFW xxx hardcore content", for: item.id)

        #expect(try await service.rescanNSFWImages() == 1)
        #expect(try items().first?.isNSFW == true)
    }

    @Test("rescanning across multiple pages flags every sensitive image and link")
    func whenRescanningAcrossMultiplePages_thenAllSensitiveImagesAndLinksFlagged() async throws {
        screener.say(false)
        try await withMode(.show) {
            for index in 0..<22 {
                var image = try png(seed: index + 1)
                image.append(contentsOf: "-\(index)".utf8)
                try await service.ingest(capture(image))
            }
            for index in 0..<3 {
                let urlText = "https://www.pornhub.com/view_video.php?viewkey=\(index)"
                let urlData = Data(urlText.utf8)
                try await service.ingest(PasteboardCapture(
                    typeIdentifier: "public.utf8-plain-text", payload: urlData, payloadString: urlText,
                    contentHash: SHA256.hash(data: urlData).map { String(format: "%02x", $0) }.joined()
                ))
            }
            await service.waitForBackgroundWork()
        }
        #expect(try items().count == 25)
        screener.say(true)

        #expect(try await service.rescanNSFWImages() == 25)
        let flagged = try items().filter(\.isNSFW)
        #expect(flagged.count == 25)
    }

    @Test("rescanning an image with explicit recognized text skips the image screener")
    func whenRescanningImageWithExplicitRecognizedText_thenScreenerIsNotCalled() async throws {
        screener.say(false)
        try await withMode(.show) {
            try await service.ingest(capture(png()))
            await service.waitForBackgroundWork()
        }
        let item = try #require(items().first)
        try recognizedTexts.save("Explicit NSFW xxx hardcore content", for: item.id)

        screener.say(true)
        screener.resetCalls()
        #expect(try await service.rescanNSFWImages() == 1)
        #expect(screener.callCount == 0)
        #expect(try items().first?.isNSFW == true)
    }
}
