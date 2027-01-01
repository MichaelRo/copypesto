// SPDX-License-Identifier: MIT
import AppKit
import CryptoKit
import ImageIO
import SwiftData
import Testing
@testable import PestoCore

private final class FetchLog: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []

    var requested: [URL] {
        lock.withLock { urls }
    }

    func add(_ url: URL) {
        lock.withLock { urls.append(url) }
    }
}

private func animatedGIF() -> Data {
    SeedFixtures.animatedGIFData(side: 32)
}

private func animatedAPNG() -> Data? {
    let gif = animatedGIF()
    guard let source = CGImageSourceCreateWithData(gif as CFData, nil) else { return nil }
    let output = NSMutableData()
    let count = CGImageSourceGetCount(source)
    guard let destination = CGImageDestinationCreateWithData(output, "public.png" as CFString, count, nil) else {
        return nil
    }
    CGImageDestinationSetProperties(
        destination, [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGLoopCount: 0]] as CFDictionary
    )
    for index in 0..<count {
        guard let frame = CGImageSourceCreateImageAtIndex(source, index, nil) else { return nil }
        CGImageDestinationAddImage(
            destination, frame, [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGDelayTime: 0.1]] as CFDictionary
        )
    }
    return CGImageDestinationFinalize(destination) ? output as Data : nil
}

private func stillPNG() -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )
    return rep?.representation(using: .png, properties: [:]) ?? Data()
}

@Suite("A GIF copied from a browser is fetched and plays", .serialized)
struct GIFUpgradeTests {
    private let container: ModelContainer
    private let service: StorageService
    private let address = URL(string: "https://media.example.com/cats/dance.gif")

    init() async throws {
        container = try ModelContainerSetup.makeInMemory()
        service = Self.makeService(container: container, fetching: nil)
    }

    private static func makeService(
        container: ModelContainer, fetching fetcher: (@Sendable (URL) async -> Data?)?
    )
    -> StorageService {
        StorageService(modelContainer: container, environment: .testing {
            $0.textRecognizer = NilRecognizer()
            $0.imageScreener = NeverFlagged()
            $0.remoteGIFFetcher = fetcher
        })
    }

    private func capture(source: URL?) -> PasteboardCapture {
        let png = stillPNG()
        return PasteboardCapture(
            typeIdentifier: "public.png", payload: png,
            contentHash: SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined(), sourceImageURL: source
        )
    }

    private func onlyItem() throws -> ClipboardItem {
        try #require(try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first)
    }

    @Test("the still picture becomes the GIF when the fetch succeeds, so the card plays and a paste carries it")
    func whenFetched_thenTheClipIsTheGIF() async throws {
        let log = FetchLog()
        let gif = animatedGIF()
        let service = Self.makeService(container: container, fetching: { url in
            log.add(url)
            return gif
        })

        try await service.ingest(capture(source: address))
        await service.waitForBackgroundWork()

        let item = try onlyItem()
        #expect(log.requested == [address])
        #expect(item.blob?.mimeType == "com.compuserve.gif")
        #expect(item.blob?.decryptedData() == gif)
        #expect(item.byteSize == gif.count)
        #expect(item.pixelWidth == 32)
        #expect(item.pixelHeight == 32)
    }

    @Test("the fingerprint of the still picture goes with it: it describes bytes the clip no longer holds")
    func whenUpgraded_thenTheStillsFingerprintIsDropped() async throws {
        let gif = animatedGIF()
        try await service.ingest(capture(source: nil))
        let before = try onlyItem()
        #expect(before.metadata.pictureFingerprint != nil)

        await service.upgrade(before.id, toGIF: gif)

        #expect(try onlyItem().metadata.pictureFingerprint == nil)
    }

    @Test("a picture's signals are read when it is copied, and read again from the GIF that replaces it")
    func whenUpgraded_thenTheSignalsDescribeTheGIF() async throws {
        try await service.ingest(capture(source: nil))
        let before = try onlyItem()
        #expect(before.metadata.pictureSignals?.hasTransparency == true)

        await service.upgrade(before.id, toGIF: animatedGIF())

        #expect(try onlyItem().metadata.pictureSignals?.hasTransparency == false)
    }

    @Test("an animation that arrives as another format is stored as a GIF with all its frames")
    func whenFetchedAnimationIsNotAGIF_thenItIsStoredAsGIF() async throws {
        let apng = try #require(animatedAPNG(), "this system cannot write an animated PNG")
        let service = Self.makeService(container: container, fetching: { _ in apng })

        try await service.ingest(capture(source: address))
        await service.waitForBackgroundWork()

        let item = try onlyItem()
        let stored = try #require(item.blob?.decryptedData())
        #expect(item.blob?.mimeType == "com.compuserve.gif")
        #expect(stored.isGIF)
        #expect(try CGImageSourceGetCount(#require(CGImageSourceCreateWithData(stored as CFData, nil))) > 1)
    }

    @Test("a still picture fetched in place of the animation changes nothing")
    func whenFetchedPictureIsStill_thenTheClipStaysAsItWas() async throws {
        let service = Self.makeService(container: container, fetching: { _ in stillPNG() })

        try await service.ingest(capture(source: address))
        await service.waitForBackgroundWork()

        #expect(try onlyItem().blob?.mimeType == "public.png")
    }

    @Test("when upgraded to GIF, thumbnail service returns animated thumbnail instead of stale still cache")
    func whenUpgradedToGIF_thenThumbnailServiceReturnsAnimated() async throws {
        let gif = animatedGIF()
        let (releaseStream, releaseFetch) = AsyncStream<Void>.makeStream()
        let service = Self.makeService(container: container, fetching: { _ in
            var iterator = releaseStream.makeAsyncIterator()
            _ = await iterator.next()
            return gif
        })
        let thumbnailService = ThumbnailService(modelContainer: container)

        try await service.ingest(capture(source: address))
        let item = try onlyItem()

        // Prewarm and load the still thumbnail strictly before the background GIF fetch completes.
        await ThumbnailService.prewarm(id: item.id, imageData: stillPNG(), maxPixel: 480)
        let initialThumb = await thumbnailService.thumbnail(for: item.id, maxPixel: 480)
        #expect(initialThumb?.isAnimated == false)

        releaseFetch.yield()
        releaseFetch.finish()

        // Wait for background GIF upgrade
        await service.waitForBackgroundWork()

        // After upgrade, thumbnailService must return isAnimated == true, not the stale cached PNG
        let upgradedThumb = await thumbnailService.thumbnail(for: item.id, maxPixel: 480)
        #expect(upgradedThumb?.isAnimated == true)
    }

    @Test("an upgraded GIF replaces a still previously loaded at preview resolution")
    func whenStillWasPreviewed_thenGIFReplacesTheLargeThumbnail() async throws {
        try await service.ingest(capture(source: nil))
        let id = try onlyItem().id
        let thumbnails = ThumbnailService(modelContainer: container)
        let before = await thumbnails.thumbnail(for: id, maxPixel: 2048)
        #expect(before?.isAnimated == false)

        await service.upgrade(id, toGIF: animatedGIF())

        let after = await thumbnails.thumbnail(for: id, maxPixel: 2048)
        #expect(after?.isAnimated == true)
    }

    @Test("nothing is fetched without an address, and a copy that is already a GIF is left alone")
    func whenNoAddressOrAlreadyAGIF_thenNothingIsFetched() async throws {
        let log = FetchLog()
        let service = Self.makeService(container: container, fetching: { url in
            log.add(url)
            return animatedGIF()
        })
        try await service.ingest(capture(source: nil))
        let gifBytes = animatedGIF()
        try await service.ingest(PasteboardCapture(
            typeIdentifier: "com.compuserve.gif", payload: gifBytes,
            contentHash: SHA256.hash(data: gifBytes).map { String(format: "%02x", $0) }.joined(),
            sourceImageURL: address
        ))
        await service.waitForBackgroundWork()

        #expect(log.requested.isEmpty)
    }

    @Test("a failed or refused fetch leaves the still picture as it was")
    func whenTheFetchFails_thenTheStillStays() async throws {
        let service = Self.makeService(container: container, fetching: { _ in nil })

        try await service.ingest(capture(source: address))
        await service.waitForBackgroundWork()

        let item = try onlyItem()
        #expect(item.blob?.mimeType == "public.png")
        #expect(item.type == .image)
    }

    @Test("bytes that are not a GIF are never stored in place of the picture")
    func whenTheBodyIsNotAGIF_thenItIsIgnored() async throws {
        let service = Self.makeService(container: container, fetching: { _ in Data("<html>not a gif</html>".utf8) })

        try await service.ingest(capture(source: address))
        await service.waitForBackgroundWork()

        #expect(try onlyItem().blob?.mimeType == "public.png")
    }

    @Test("without a fetcher (a test host, or the switch off) nothing happens")
    func whenNoFetcher_thenTheStillStays() async throws {
        try await service.ingest(capture(source: address))
        await service.waitForBackgroundWork()
        #expect(try onlyItem().blob?.mimeType == "public.png")
    }

    @Test("a clip deleted while its GIF is on the way stays deleted")
    func whenDeletedMeanwhile_thenNothingComesBack() async throws {
        let service = Self.makeService(container: container, fetching: { _ in
            try? await Task.sleep(for: .milliseconds(100))
            return animatedGIF()
        })
        try await service.ingest(capture(source: address))
        let id = try onlyItem().id
        _ = try await service.deleteItems(ids: [id], reason: .user)

        await service.waitForBackgroundWork()

        #expect(try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).isEmpty)
    }
}

private struct NilRecognizer: TextRecognizing {
    func recognize(imageData _: Data) async -> String? {
        nil
    }
}

private struct NeverFlagged: ImageSensitivityScreening {
    func isSensitive(imageData _: Data) async -> Bool {
        false
    }
}

@Suite("The watcher reads the address of a copied GIF")
struct GIFAddressCaptureTests {
    @Test("a still picture with an img tag naming a GIF carries that address")
    func whenPNGAndHTML_thenAddressCaptured() async {
        let board = FakePasteboard()
        let watcher = PasteboardWatcher(
            pasteboard: board,
            frontmostProvider: FakeFrontmost(bundleID: "com.google.Chrome")
        )
        let captures = CaptureCollector()
        await watcher.onCapture { captures.append($0) }
        let html = "<meta charset='utf-8'><img src=\"https://media.example.com/cats/dance.gif\"/>"

        board.write(
            types: [.png, .html], data: [.png: stillPNG(), .html: Data(html.utf8)], strings: [.html: html]
        )
        await watcher.tick()

        #expect(captures.first?.sourceImageURL?.absoluteString == "https://media.example.com/cats/dance.gif")
    }

    @Test("a still picture with an img tag naming an animated WebP carries that address")
    func whenPNGAndWebPAddress_thenAddressCaptured() async {
        let board = FakePasteboard()
        let watcher = PasteboardWatcher(
            pasteboard: board,
            frontmostProvider: FakeFrontmost(bundleID: "com.google.Chrome")
        )
        let captures = CaptureCollector()
        await watcher.onCapture { captures.append($0) }
        let html = "<meta charset='utf-8'><img src=\"https://media0.example.com/media/abc/giphy.webp?ct=g\"/>"

        board.write(
            types: [.png, .tiff, .html],
            data: [.png: stillPNG(), .tiff: stillPNG(), .html: Data(html.utf8)],
            strings: [.html: html]
        )
        await watcher.tick()

        #expect(captures.first?.sourceImageURL?.pathExtension == "webp")
    }

    @Test("a picture without such a tag carries none")
    func whenNoHTML_thenNoAddress() async {
        let board = FakePasteboard()
        let watcher = PasteboardWatcher(
            pasteboard: board,
            frontmostProvider: FakeFrontmost(bundleID: "com.apple.Preview")
        )
        let captures = CaptureCollector()
        await watcher.onCapture { captures.append($0) }

        board.write(types: [.png], data: [.png: stillPNG()])
        await watcher.tick()

        #expect(captures.first?.sourceImageURL == nil)
    }

    @Test("a still picture with a standalone HTTPS GIF URL flavour carries that address (B44)")
    func whenStillAndStandaloneGIFURL_thenAddressCaptured() async {
        let board = FakePasteboard()
        let watcher = PasteboardWatcher(
            pasteboard: board,
            frontmostProvider: FakeFrontmost(bundleID: "com.apple.Safari")
        )
        let captures = CaptureCollector()
        await watcher.onCapture { captures.append($0) }
        let urlString = "https://media.example.com/solo/tab.gif"

        board.write(
            types: [.tiff, .URL],
            data: [.tiff: stillPNG(), .URL: Data(urlString.utf8)],
            strings: [.URL: urlString]
        )
        await watcher.tick()

        #expect(captures.first?.sourceImageURL?.absoluteString == urlString)
    }

    @Test("standalone URL fallback rejects insecure, local, search-engine, and non-animated URLs (B44)", arguments: [
        "http://media.example.com/solo/tab.gif",
        "https://localhost/solo/tab.gif",
        "https://www.google.com/imgres/cat.gif",
        "https://media.example.com/solo/photo.png"
    ])
    func whenStandaloneURLIsIneligible_thenIgnored(urlString: String) async {
        let board = FakePasteboard()
        let watcher = PasteboardWatcher(
            pasteboard: board,
            frontmostProvider: FakeFrontmost(bundleID: "com.apple.Safari")
        )
        let captures = CaptureCollector()
        await watcher.onCapture { captures.append($0) }

        board.write(
            types: [.tiff, .URL],
            data: [.tiff: stillPNG(), .URL: Data(urlString.utf8)],
            strings: [.URL: urlString]
        )
        await watcher.tick()

        #expect(captures.first?.sourceImageURL == nil)
    }

    @Test("oversized GIF refusal notifies when keeping a still frame and when deleting a 0-byte placeholder (B51)")
    func whenGIFExceedsDownloadLimit_thenNotifies() async throws {
        let address = try #require(URL(string: "https://media.example.com/huge.gif"))

        let stillContainer = try ModelContainerSetup.makeInMemory()
        let stillNotices = NoticeBox()
        let stillService = StorageService(modelContainer: stillContainer, environment: .testing {
            $0.textRecognizer = NilRecognizer()
            $0.imageScreener = NeverFlagged()
            $0.remoteGIFOutcomeFetcher = { _ in .tooLarge }
            $0.onGIFRefused = { stillNotices.append($0) }
        })
        let png = stillPNG()
        try await stillService.ingest(PasteboardCapture(
            typeIdentifier: "public.png", payload: png,
            contentHash: SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined(),
            sourceImageURL: address
        ))
        await stillService.waitForBackgroundWork()
        #expect(try ModelContext(stillContainer).fetch(FetchDescriptor<ClipboardItem>()).count == 1)
        #expect(stillNotices.all.count == 1)
        #expect(stillNotices.all.first?.contains("MB") == true)

        let emptyContainer = try ModelContainerSetup.makeInMemory()
        let emptyNotices = NoticeBox()
        let emptyService = StorageService(modelContainer: emptyContainer, environment: .testing {
            $0.textRecognizer = NilRecognizer()
            $0.imageScreener = NeverFlagged()
            $0.remoteGIFOutcomeFetcher = { _ in .tooLarge }
            $0.onGIFRefused = { emptyNotices.append($0) }
        })
        try await emptyService.ingest(PasteboardCapture(
            typeIdentifier: "com.compuserve.gif", payload: Data(),
            contentHash: SHA256.hash(data: Data(address.absoluteString.utf8)).map { String(format: "%02x", $0) }
                .joined(),
            sourceImageURL: address
        ))
        await emptyService.waitForBackgroundWork()
        #expect(try ModelContext(emptyContainer).fetch(FetchDescriptor<ClipboardItem>()).isEmpty)
        #expect(emptyNotices.all.count == 1)
        #expect(emptyNotices.all.first?.contains("MB") == true)
    }

    @Test("a fetched GIF the store refuses to save leaves no empty card, and says so")
    func whenTheGIFIsNotSaved_thenTheEmptyPlaceholderGoesAndNotifies() async throws {
        struct Refused: Error {}
        let address = try #require(URL(string: "https://media.example.com/cat.gif"))
        let container = try ModelContainerSetup.makeInMemory()
        let gif = animatedGIF()
        let notices = NoticeBox()
        let service = StorageService(modelContainer: container, environment: .testing {
            $0.textRecognizer = NilRecognizer()
            $0.imageScreener = NeverFlagged()
            $0.remoteGIFOutcomeFetcher = { _ in .data(gif) }
            $0.onGIFRefused = { notices.append($0) }
            $0.verdictSaving.beforeSave = { throw Refused() }
            $0.verdictSaving.retryDelays = [.zero]
        })

        try await service.ingest(PasteboardCapture(
            typeIdentifier: "com.compuserve.gif", payload: Data(),
            contentHash: SHA256.hash(data: Data(address.absoluteString.utf8)).map { String(format: "%02x", $0) }
                .joined(),
            sourceImageURL: address
        ))
        await service.waitForBackgroundWork()

        #expect(try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).isEmpty)
        #expect(notices.all.count == 1)
    }

    @Test("an HTML-only 0-byte GIF placeholder upgrades on success and notifies when removed on failure (B51)")
    func whenHTMLOnlyGIFPlaceholder_thenUpgradesOrNotifiesOnFailure() async throws {
        let gif = animatedGIF()
        let container1 = try ModelContainerSetup.makeInMemory()
        let service1 = StorageService(modelContainer: container1, environment: .testing {
            $0.textRecognizer = NilRecognizer()
            $0.imageScreener = NeverFlagged()
            $0.remoteGIFFetcher = { _ in gif }
        })
        let address = try #require(URL(string: "https://media.example.com/html-only.gif"))
        try await service1.ingest(PasteboardCapture(
            typeIdentifier: "com.compuserve.gif", payload: Data(),
            contentHash: SHA256.hash(data: Data(address.absoluteString.utf8)).map { String(format: "%02x", $0) }
                .joined(),
            sourceImageURL: address
        ))
        await service1.waitForBackgroundWork()
        let upgraded = try #require(try ModelContext(container1).fetch(FetchDescriptor<ClipboardItem>()).first)
        #expect(upgraded.byteSize == gif.count)
        #expect(upgraded.blob?.decryptedData() == gif)

        let container2 = try ModelContainerSetup.makeInMemory()
        let notices = NoticeBox()
        let service2 = StorageService(modelContainer: container2, environment: .testing {
            $0.textRecognizer = NilRecognizer()
            $0.imageScreener = NeverFlagged()
            $0.remoteGIFFetcher = { _ in nil }
            $0.onGIFRefused = { notices.append($0) }
        })
        try await service2.ingest(PasteboardCapture(
            typeIdentifier: "com.compuserve.gif", payload: Data(),
            contentHash: SHA256.hash(data: Data(address.absoluteString.utf8)).map { String(format: "%02x", $0) }
                .joined(),
            sourceImageURL: address
        ))
        await service2.waitForBackgroundWork()
        #expect(try ModelContext(container2).fetch(FetchDescriptor<ClipboardItem>()).isEmpty)
        #expect(notices.all.count == 1)
    }
}

private final class NoticeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var messages: [String] = []
    var all: [String] {
        lock.withLock { messages }
    }

    func append(_ message: String) {
        lock.withLock { messages.append(message) }
    }
}
