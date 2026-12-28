// SPDX-License-Identifier: MIT
import AppKit
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore

/// AGENTS.md security invariant 2: "All blob storage is encrypted at rest ... on-disk bytes differ from plaintext."
/// Nothing tested that against a real store on disk; the crypto tests only used an in-memory key.
@Suite("On-disk store contains no plaintext")
struct OnDiskEncryptionTests {
    private let snippet = "dear customer, your reference is \(UUID().uuidString)"

    private func sha(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func textCapture(_ text: String, bundleID: String? = nil) -> PasteboardCapture {
        PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text",
            payload: Data(text.utf8),
            payloadString: text,
            frontmostBundleID: bundleID,
            contentHash: sha(text)
        )
    }

    /// Every byte of every file under `directory`: the SQLite file, its WAL and shm, and external storage.
    private func allBytes(under directory: URL) throws -> [(name: String, data: Data)] {
        let enumerator = try #require(FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey]
        ))
        var files: [(String, Data)] = []
        for case let url as URL in enumerator {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            try files.append((url.lastPathComponent, Data(contentsOf: url)))
        }
        return files
    }

    private func contains(_ needle: String, in files: [(name: String, data: Data)]) -> Bool {
        let bytes = Data(needle.utf8)
        return files.contains { $0.data.range(of: bytes) != nil }
    }

    @MainActor
    private func scanStoreBytes(
        prefix: String,
        populate: @MainActor (ModelContainer, StorageService) async throws -> Void
    ) async throws
    -> [(name: String, data: Data)] {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files: [(name: String, data: Data)]
        do {
            let container = try ModelContainer(
                for: ClipboardItem.self, ClipboardBlob.self, DeletedItemTombstone.self, Pinboard.self,
                configurations: ModelConfiguration(
                    "clips", url: directory.appendingPathComponent("clips.store"), cloudKitDatabase: .none
                )
            )
            let service = StorageService(modelContainer: container, environment: .testing())
            try await populate(container, service)
            await service.waitForBackgroundWork()
            // A save is not a checkpoint: the bytes may still be in the write-ahead log, which is scanned too.
            files = try allBytes(under: directory)
        }
        return files
    }

    @Test("clip text, URLs and image bytes never appear in the files the store writes")
    func store_holdsOnlyCiphertext() async throws {
        let text = "quarterly notes \(UUID().uuidString)"
        let link = "https://example.com/reset?token=\(UUID().uuidString)"
        let imageMarker = "IMAGE-BYTES-\(UUID().uuidString)"
        let controlBundleID = "com.example.control-\(UUID().uuidString)"
        let title = "title-\(UUID().uuidString)"
        let note = "note-\(UUID().uuidString)"
        let tag = "tag-\(UUID().uuidString)"
        let pageTitle = "page-\(UUID().uuidString)"
        let vectorMarker = Data("VECTOR-BYTES-\(UUID().uuidString)".utf8)

        let files = try await scanStoreBytes(prefix: "pesto-ondisk") { container, service in
            try await service.ingest(textCapture(text, bundleID: controlBundleID))
            try await service.ingest(textCapture(link))
            _ = try await service.addSnippet(snippet)
            try await service.ingest(PasteboardCapture(
                typeIdentifier: "public.png",
                payload: Data(imageMarker.utf8),
                payloadString: nil,
                contentHash: sha(imageMarker)
            ))
            await service.waitForBackgroundWork()
            let context = ModelContext(container)
            let annotated = try #require(context.fetch(FetchDescriptor<ClipboardItem>())
                .first { $0.sourceBundleID == controlBundleID })
            annotated.customTitle = title
            annotated.userNote = note
            annotated.tags = [tag]
            annotated.ogTitle = pageTitle
            annotated.embeddingData = vectorMarker
            try context.save()
        }

        #expect(
            contains(controlBundleID, in: files),
            "control: the scan must be able to see a field stored in the clear"
        )
        #expect(!contains(text, in: files), "clip text is on disk in plaintext")
        #expect(!contains(link, in: files), "a URL is on disk in plaintext")
        #expect(!contains(snippet, in: files), "a snippet is on disk in plaintext")
        #expect(!contains(title, in: files), "a title is on disk in plaintext")
        #expect(!contains(note, in: files), "a note is on disk in plaintext")
        #expect(!contains(tag, in: files), "a tag is on disk in plaintext")
        #expect(!contains(pageTitle, in: files), "a page title is on disk in plaintext")
        #expect(!contains(imageMarker, in: files), "image bytes are on disk in plaintext")
        #expect(
            !files.contains { $0.data.range(of: vectorMarker) != nil },
            "a search vector is on disk in plaintext"
        )
        // A bare SHA-256 of the clip is a fingerprint anyone with the file can test guesses against (an SSN has only
        // about a billion values). The stored hash must be keyed.
        #expect(!contains(sha(text), in: files), "an unkeyed hash of the text is on disk")
        #expect(!contains(sha(link), in: files), "an unkeyed hash of the URL is on disk")
        #expect(!contains(sha(imageMarker), in: files), "an unkeyed hash of the image is on disk")
    }

    @Test("a clip big enough to be written to its own external file leaves only ciphertext there too")
    func store_externalFilesHoldOnlyCiphertext() async throws {
        let marker = "LARGE-CLIP-\(UUID().uuidString)"
        let large = String(repeating: marker + " ", count: 20_000)

        let files = try await scanStoreBytes(prefix: "pesto-ondisk-large") { _, service in
            try await service.ingest(textCapture(large))
        }

        let databaseFiles = ["clips.store", "clips.store-wal", "clips.store-shm"]
        #expect(
            files.contains { !databaseFiles.contains($0.name) },
            "control: the clip should have been written to an external file, or this proves nothing"
        )
        #expect(!contains(marker, in: files), "a large clip is on disk in plaintext")
    }

    @Test("colors and masked secret previews are sealed on disk too, leaving zero plaintext previews in SQLite")
    func store_wrappedSecretIsNotKeptAsAColour() async throws {
        let first = "password=hunter2-\(UUID().uuidString)"
        let second = "AKIAIOSFODNN7EXAMPLE secret \(UUID().uuidString)"
        let third = "token-oklch-\(UUID().uuidString)"
        let fourth = "secret-p3-\(UUID().uuidString)"
        let colour = "rgb(12, 34, 56)"
        let hexColour = "#529D6E"
        let githubToken = "ghp_1234567890abcdefghijklmnopqrstuvwxyz"

        let files = try await scanStoreBytes(prefix: "pesto-ondisk-colour") { _, service in
            try await service.ingest(textCapture("rgb(\(first))"))
            try await service.ingest(textCapture("hsl(\(second))"))
            try await service.ingest(textCapture("oklch(\(third))"))
            try await service.ingest(textCapture("color(display-p3 \(fourth))"))
            try await service.ingest(textCapture("cmyk(1, 2, 3, 4) \(first)"))
            try await service.ingest(textCapture(colour))
            try await service.ingest(textCapture(hexColour))
            try await service.ingest(textCapture(githubToken))
        }

        #expect(!contains(colour, in: files), "color preview must be sealed on disk")
        #expect(!contains(hexColour, in: files), "hex color preview must be sealed on disk")
        #expect(!contains("ghp_", in: files), "masked secret preview prefix must be sealed on disk")
        #expect(!contains("GitHub PAT", in: files), "masked secret preview label must be sealed on disk")
        #expect(!contains(first, in: files), "a wrapped password is on disk in plaintext")
        #expect(!contains(second, in: files), "a wrapped key is on disk in plaintext")
        #expect(!contains(third, in: files), "an oklch-wrapped token is on disk in plaintext")
        #expect(!contains(fourth, in: files), "a color()-wrapped secret is on disk in plaintext")
    }

    @MainActor
    @Test("a picture and a long text brought in from a collection file are ciphertext on disk")
    func store_importedCollectionPayloadsAreSealed() async throws {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 30, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(calibratedRed: 0.9, green: 0.1, blue: 0.4, alpha: 1).setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 40, height: 30)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let png = try #require(rep.representation(using: .png, properties: [:]))
        let text = "imported notes \(UUID().uuidString)"
        let file = try JSONSerialization.data(withJSONObject: [
            "version": 2,
            "collection": [
                "id": UUID().uuidString,
                "name": "Imported",
                "symbolName": "star",
                "colorHex": "#3DAF60",
                "isSmart": false
            ],
            "items": [
                [
                    "id": UUID().uuidString,
                    "timestamp": "2026-11-01T10:00:00Z",
                    "type": "image",
                    "previewText": "",
                    "tags": [String](),
                    "isPinned": false,
                    "payloadType": "public.png",
                    "payload": png.base64EncodedString()
                ],
                [
                    "id": UUID().uuidString,
                    "timestamp": "2026-11-01T10:00:00Z",
                    "type": "text",
                    "previewText": text,
                    "tags": [String](),
                    "isPinned": false,
                    "payloadType": "public.utf8-plain-text",
                    "payload": Data(text.utf8).base64EncodedString()
                ]
            ]
        ] as [String: Any])

        var importedCount = 0
        let files = try await scanStoreBytes(prefix: "pesto-ondisk-collection") { container, service in
            let result = try await HistoryExporter(modelContainer: container).importCollection(
                from: file,
                storage: service
            )
            importedCount = result.itemsImported
        }

        #expect(importedCount == 2)
        #expect(!files.contains { $0.data.range(of: png) != nil }, "an imported picture is on disk in plaintext")
        #expect(!contains(text, in: files), "an imported text is on disk in plaintext")
    }

    @Test("deleting a clip with sync enabled never writes its unkeyed SHA-256 to disk, and migration seals legacy rows")
    func store_syncTombstonesNeverHoldUnkeyedHash() async throws {
        let localText = "morning coffee order 8472"
        let remoteText = "afternoon tea order 9913"
        let legacyText = "evening dinner note 3318"
        let localHash = sha(localText)
        let remoteHash = sha(remoteText)
        let legacyHash = sha(legacyText)
        let defaults = ThrowawayDefaults.make()

        let files = try await scanStoreBytes(prefix: "pesto-ondisk-tombstone") { container, service in
            let clock = SyncClock(deviceID: "mac-a", defaults: defaults, now: { .now })
            SyncJournal.enable(for: container, clock: clock)
            defer { SyncJournal.disable(for: container) }

            try await service.ingest(textCapture(localText))
            let id = try #require(ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first?.id)
            try await service.deleteItems(ids: [id], reason: .user)

            let remoteTombstone = SyncTombstoneRecord(id: UUID(), kind: .item, plainHash: remoteHash)
            let remoteRecord = try SyncRecord(
                kind: .tombstone, sequence: 1, stamp: SyncStamp(wallMillis: 2_000_000, counter: 0, deviceID: "mac-b"),
                metadata: SyncRecord.encode(remoteTombstone)
            )
            _ = try await service.applySync([remoteRecord])

            let legacyRow = DeletedItemTombstone(id: UUID())
            legacyRow.plainHash = legacyHash
            legacyRow.kindRaw = "item"
            let ctx = ModelContext(container)
            ctx.insert(legacyRow)
            try ctx.saveOrRollback()
            let migrated = try await service.sealTombstoneHashes()
            #expect(migrated.sealed == 1 && migrated.failed == 0)

            let rows = try ModelContext(container).fetch(FetchDescriptor<DeletedItemTombstone>())
            #expect(rows.count == 3)
            #expect(rows.allSatisfy { $0.plainHash == nil && $0.keyedHash != nil && $0.sealedPlainHash != nil })
        }

        #expect(!contains(localHash, in: files), "local tombstone wrote unkeyed SHA-256 to disk")
        #expect(!contains(remoteHash, in: files), "received tombstone wrote unkeyed SHA-256 to disk")
    }
}
