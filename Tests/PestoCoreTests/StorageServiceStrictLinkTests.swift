// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Strict links are screened before they reach history")
@MainActor
struct StorageServiceStrictLinkTests {
    private let flagged = "https://example.org/nsfw"
    private let ordinary = "https://example.org/health/sexual-health"

    private func capture(_ text: String) -> PasteboardCapture {
        let payload = Data(text.utf8)
        return PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: payload, payloadString: text,
            contentHash: payload.sha256Hex
        )
    }

    @Test("Strict admits ordinary and unknown URLs and refuses a flagged URL before saving")
    func whenStrictCapturesLinks_thenOnlyLocallyFlaggedLinksAreRefused() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing {
            $0.skipExplicitLinks = { true }
        })
        try await service.ingest(capture(ordinary))
        await #expect(throws: MediaAdmissionError.explicitLink) {
            try await service.ingest(capture(flagged))
        }
        let context = ModelContext(container)
        let items = try context.fetch(FetchDescriptor<ClipboardItem>())
        #expect(items.map(\.displayPreviewText) == [ordinary])
        let clip = try #require(items.first)
        await #expect(throws: MediaAdmissionError.explicitLink) {
            try await service.updateText(id: clip.id, text: flagged)
        }
        #expect(try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first?
            .displayPreviewText == ordinary)
    }

    @Test(
        "Strict filters JSON history and text-only collection imports",
        arguments: ["history", "historyFile", "collection"]
    )
    func whenStrictImportsTextRecords_thenFlaggedURLsStayOut(format: String) async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let storage = StorageService(modelContainer: container, environment: .testing {
            $0.skipExplicitLinks = { true }
        })
        let exporter = HistoryExporter(modelContainer: container)
        let records = [flagged, ordinary].map {
            HistoryExporter.HistoryRecord(
                id: UUID(), timestamp: .now, type: "url", previewText: $0, sourceApp: nil,
                sourceBundleID: nil, customTitle: nil, userNote: nil, tags: [], isPinned: false
            )
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if format == "collection" {
            let collection = HistoryExporter.CollectionExportPayload(
                version: 1, collection: .init(name: "Links", symbolName: "link", colorHex: "#2F8B4C"),
                items: records
            )
            let result = try await exporter.importCollection(from: encoder.encode(collection), storage: storage)
            #expect(result.itemsImported == 1)
        } else if format == "historyFile" {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try encoder.encode(records).write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            let imported = try await exporter.importRecords(fromFile: file, screensExplicitLinks: true)
            #expect(imported == 1)
        } else {
            let imported = try await exporter.importRecords(from: encoder.encode(records), screensExplicitLinks: true)
            #expect(imported == 1)
        }
        let context = ModelContext(container)
        #expect(try context.fetch(FetchDescriptor<ClipboardItem>()).map(\.displayPreviewText) == [ordinary])
    }

    @Test("A flagged inbound link is ignored and later records continue")
    func whenSyncReceivesFlaggedLink_thenNoClipOrDeletionIsRecorded() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing {
            $0.skipExplicitLinks = { true }
        })
        let records = try [flagged, ordinary].enumerated().map { index, text in
            let capture = capture(text)
            let meta = SyncItemRecord(
                id: UUID(), plainHash: capture.contentHash, mimeType: capture.typeIdentifier, timestamp: .now
            )
            return try SyncRecord(
                kind: .item, sequence: UInt64(index + 1),
                stamp: SyncStamp(wallMillis: UInt64(index + 1), counter: 0, deviceID: "peer"),
                metadata: SyncRecord.encode(meta), payload: capture.payload
            )
        }
        let summary = try await service.applySync(records)
        let context = ModelContext(container)
        #expect(summary.added == 1)
        #expect(summary.ignored == 1)
        #expect(try context.fetchCount(FetchDescriptor<DeletedItemTombstone>()) == 0)
        #expect(try context.fetch(FetchDescriptor<ClipboardItem>()).map(\.displayPreviewText) == [ordinary])
    }

    private struct PermittedScreener: ImageSensitivityScreening {
        func isSensitive(imageData _: Data) async -> Bool {
            false
        }

        func verdict(imageData _: Data) async -> ImageScreeningVerdict {
            .permitted
        }
    }

    @Test("Strict with no remote GIF fetcher admits a verified local still and strips sourceImageURL")
    func whenStrictHasNoRemoteFetcher_thenVerifiedStillIsAdmittedWithoutUpgradeURL() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing {
            $0.imageScreener = PermittedScreener()
            $0.skipSensitiveMedia = { true }
            $0.remoteGIFFetcher = nil
        })
        let png = try #require(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
        ))
        let url = try #require(URL(string: "https://example.org/photo.gif"))
        let stillCapture = PasteboardCapture(
            typeIdentifier: "public.png", payload: png, contentHash: png.sha256Hex, sourceImageURL: url
        )
        try await service.ingest(stillCapture)
        let context = ModelContext(container)
        let items = try context.fetch(FetchDescriptor<ClipboardItem>())
        #expect(items.count == 1)

        let emptyCapture = PasteboardCapture(
            typeIdentifier: "public.png", payload: Data(), contentHash: Data().sha256Hex, sourceImageURL: url
        )
        await #expect(throws: MediaAdmissionError.unavailable) {
            try await service.ingest(emptyCapture)
        }

        let nilReturningContainer = try ModelContainerSetup.makeInMemory()
        let nilReturningService = StorageService(modelContainer: nilReturningContainer, environment: .testing {
            $0.imageScreener = PermittedScreener()
            $0.skipSensitiveMedia = { true }
            $0.remoteGIFFetcher = { _ in nil }
        })
        try await nilReturningService.ingest(stillCapture)
        #expect(try ModelContext(nilReturningContainer).fetch(FetchDescriptor<ClipboardItem>()).count == 1)
    }
}
