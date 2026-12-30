// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore
@testable import PestoExtensionCore

@Suite("The app empties the shared inbox through ingest")
struct InboxDrainTests {
    private struct Fixture {
        let directory: URL
        let inbox: SharedInbox
        let key: Curve25519.KeyAgreement.PrivateKey
        let container: ModelContainer
        let service: StorageService

        init() throws {
            directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("pesto-drain-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            inbox = SharedInbox(root: directory.appendingPathComponent("Group", isDirectory: true))
            key = try InboxKeyStore(secrets: MemorySecrets()).loadOrCreate()
            try inbox.publish(InboxPublicKey(key.publicKey))
            container = try ModelContainerSetup.openClips(storeURL: directory.appendingPathComponent("clips.store"))
            service = StorageService(modelContainer: container, environment: .testing())
        }

        var drain: InboxDrain {
            InboxDrain(inbox: inbox, privateKey: key)
        }

        func items() throws -> [ClipboardItem] {
            try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
        }

        func bytes(under url: URL) throws -> [Data] {
            let enumerator = try #require(FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil))
            return try enumerator.compactMap { $0 as? URL }
                .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
                .map { try Data(contentsOf: $0) }
        }
    }

    private let secret = "ghp_8fK2mQ9xLr4TzW7nB1vC6yH3sJ5dE0aGpU2i"

    @Test("shared text, a link and a picture become clips, the files go, and a second run adds nothing")
    func whenDrained_thenEachFileIsIngestedOnceAndRemoved() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let text = "shared from Notes \(UUID().uuidString)"
        let link = "https://example.com/recipe/\(UUID().uuidString)"
        let picture = Data("PICTURE-BYTES-\(UUID().uuidString)".utf8)
        try fixture.inbox.deposit(#require(InboxItem.text(text)))
        let linkURL = try #require(URL(string: link))
        try fixture.inbox.deposit(#require(InboxItem.link(linkURL)))
        try fixture.inbox.deposit(InboxItem(typeIdentifier: "public.png", payload: picture, createdAt: .now))

        let groupBytes = try fixture.bytes(under: fixture.inbox.root)
        for needle in [Data(text.utf8), Data(link.utf8), picture] {
            #expect(!groupBytes.contains { $0.range(of: needle) != nil }, "plaintext in the group container")
        }

        let report = await fixture.drain.run(into: fixture.service)
        await fixture.service.waitForBackgroundWork()

        #expect(report.added == 3)
        #expect(report.problems == 0)
        #expect(fixture.inbox.pendingFiles().isEmpty)
        let items = try fixture.items()
        #expect(items.count == 3)
        #expect(Set(items.map(\.type)) == [.text, .url, .image])
        #expect(items.contains { $0.displayPreviewText == link && $0.type == .url })

        let again = await fixture.drain.run(into: fixture.service)
        #expect(again == InboxDrain.Report())
        #expect(try fixture.items().count == 3)

        let everything = try fixture.bytes(under: fixture.directory)
        for needle in [Data(text.utf8), Data(link.utf8), picture] {
            #expect(!everything.contains { $0.range(of: needle) != nil }, "plaintext on disk after the drain")
        }
    }

    @Test("draining a saved selection promotes the existing clip and draining again keeps the same order")
    func whenASelectionIsSavedAgain_thenTheStoredClipMovesOnce() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let original = try #require(InboxItem.text("Original selection", at: .now - 90))
        let newer = try #require(InboxItem.text("Newer clip", at: .now - 60))
        try await fixture.service.ingest(InboxDrain.capture(of: original))
        try await fixture.service.ingest(InboxDrain.capture(of: newer))
        let id = try #require(try fixture.items().first(where: { $0.displayPreviewText == "Original selection" })).id
        try fixture.inbox.deposit(#require(InboxItem.text("Original selection")))

        let report = await fixture.drain.run(into: fixture.service)
        #expect(report.added == 1)
        let promoted = try fixture.items().sorted { $0.timestamp > $1.timestamp }
        #expect(promoted.count == 2)
        #expect(promoted.first?.id == id)
        #expect(await fixture.drain.run(into: fixture.service) == InboxDrain.Report())
        let afterRetry = try fixture.items().sorted { $0.timestamp > $1.timestamp }
        #expect(afterRetry.map(\.id) == promoted.map(\.id))
        #expect(afterRetry.map(\.timestamp) == promoted.map(\.timestamp))
    }

    @Test("a shared secret is masked like a copied one")
    func whenASecretIsShared_thenItIsMasked() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        try fixture.inbox.deposit(#require(InboxItem.text(secret)))

        _ = await fixture.drain.run(into: fixture.service)
        await fixture.service.waitForBackgroundWork()

        let item = try #require(try fixture.items().first)
        #expect(item.sensitivityRaw != nil)
        #expect(!item.gridPreview.contains(secret))
    }

    @Test("a shared .pesto collection file drains into collectionFiles instead of creating a file clip")
    func whenCollectionFileIsShared_thenRoutedToCollectionFilesNotIngested() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let sample = Data(#"{"version":1,"collection":{"name":"Travel"}}"#.utf8)
        try fixture.inbox.deposit(#require(InboxItem.collectionFile(sample)))

        let report = await fixture.drain.run(into: fixture.service)

        #expect(report.collectionFiles == [sample])
        #expect(report.added == 0)
        #expect(try fixture.items().isEmpty)
        #expect(fixture.inbox.pendingFiles().count == 1)
        let pending = try #require(report.pendingCollectionFiles.first)
        fixture.inbox.remove(named: pending.fileName)
        #expect(fixture.inbox.pendingFiles().isEmpty)
    }

    @Test("a file for another key, a truncated file and an oversized file are removed and counted, never ingested")
    func whenFilesDoNotOpen_thenTheyAreRemovedAndCounted() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let other = Curve25519.KeyAgreement.PrivateKey()
        try FileManager.default.createDirectory(at: fixture.inbox.directory, withIntermediateDirectories: true)
        func plant(_ data: Data) throws {
            try data.write(to: fixture.inbox.directory.appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(AppIdentity.inboxFileExtension))
        }
        let good = try InboxEnvelope.seal(
            #require(InboxItem.text("half a note")), to: InboxPublicKey(fixture.key.publicKey)
        )
        try plant(InboxEnvelope.seal(#require(InboxItem.text("not for you")), to: InboxPublicKey(other.publicKey)))
        try plant(good.prefix(good.count / 2))
        try plant(Data(count: InboxPolicy.maxFileBytes + 1))

        let report = await fixture.drain.run(into: fixture.service)

        #expect(report.discarded == 3)
        #expect(report.added == 0)
        #expect(fixture.inbox.pendingFiles().isEmpty)
        #expect(try fixture.items().isEmpty)
    }

    @Test("an item over the size limit of one copy is refused and removed, never ingested")
    func whenOverTheCopyLimit_thenRefusedAndRemoved() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let item = InboxItem(
            typeIdentifier: "public.utf8-plain-text",
            payload: Data(repeating: 0x61, count: ClipSizePolicy.maxTextBytes + 1), createdAt: .now
        )
        try FileManager.default.createDirectory(at: fixture.inbox.directory, withIntermediateDirectories: true)
        let sealedOverLimit = try Self.sealUnchecked(item, to: InboxPublicKey(fixture.key.publicKey))
        try sealedOverLimit.write(to: fixture.inbox.directory.appendingPathComponent("big")
            .appendingPathExtension(AppIdentity.inboxFileExtension))

        let report = await fixture.drain.run(into: fixture.service)

        #expect(report.added == 0)
        #expect(report.problems == 1)
        #expect(fixture.inbox.pendingFiles().isEmpty)
        #expect(try fixture.items().isEmpty)
    }

    @Test("a keyboard copy is added as a paste from the clipboard, and one from another device says so")
    func whenTheItemCameFromTheKeyboard_thenItIsAPasteAndKeepsWhereItCameFrom() throws {
        let local = try #require(InboxItem.text("copied in Notes")).from(.clipboard(isRemote: false))
        let remote = try #require(InboxItem.text("copied on the Mac")).from(.clipboard(isRemote: true))
        let shared = try #require(InboxItem.text("shared"))
        #expect(InboxDrain.capture(of: local).captureMethod == .paste)
        #expect(!InboxDrain.capture(of: local).isRemote)
        #expect(InboxDrain.capture(of: remote).captureMethod == .paste)
        #expect(InboxDrain.capture(of: remote).isRemote)
        #expect(InboxDrain.capture(of: shared).captureMethod == .share)
        #expect(!InboxDrain.capture(of: shared).isRemote)
    }

    @Test("a shared picture's sourceImageURL threads into PasteboardCapture and triggers GIF upgrade")
    func whenSharedItemHasSourceImageURL_thenDrainThreadsItIntoIngest() async throws {
        let gifURL = try #require(URL(string: "https://media.giphy.com/media/shared/giphy.gif"))
        let still = Data("STILL-FRAME".utf8)
        let item = InboxItem(typeIdentifier: "public.png", payload: still, createdAt: .now, sourceImageURL: gifURL)
        let capture = InboxDrain.capture(of: item)
        #expect(capture.sourceImageURL == gifURL)

        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let gif = SeedFixtures.animatedGIFData(side: 16)
        let service = StorageService(modelContainer: fixture.container, environment: .testing {
            $0.remoteGIFFetcher = { requested in requested == gifURL ? gif : nil }
        })
        try fixture.inbox.deposit(item)

        let report = await fixture.drain.run(into: service)
        await service.waitForBackgroundWork()

        #expect(report.added == 1)
        let saved = try #require(try fixture.items().first)
        #expect(saved.mimeType == "com.compuserve.gif")
        #expect(saved.blob?.decryptedData() == gif)
    }

    @Test("draining an older duplicate does not bump it ahead of a newer clip")
    func whenOlderDuplicateDrains_thenNewerClipStaysNewest() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let now = Date.now
        let olderDate = now.addingTimeInterval(-300)
        let newerDate = now.addingTimeInterval(-60)

        let olderCapture = PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text",
            payload: Data("older clip".utf8),
            payloadString: "older clip",
            timestamp: olderDate,
            contentHash: Data(SHA256.hash(data: Data("older clip".utf8))).hexString
        )
        let newerCapture = PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text",
            payload: Data("newer clip".utf8),
            payloadString: "newer clip",
            timestamp: newerDate,
            contentHash: Data(SHA256.hash(data: Data("newer clip".utf8))).hexString
        )
        try await fixture.service.ingest(olderCapture)
        try await fixture.service.ingest(newerCapture)

        let inboxItem = InboxItem(
            typeIdentifier: "public.utf8-plain-text",
            payload: Data("older clip".utf8),
            createdAt: olderDate.addingTimeInterval(10)
        ).from(.clipboard(isRemote: true))
        try fixture.inbox.deposit(inboxItem)
        let report = await fixture.drain.run(into: fixture.service)
        #expect(report.added == 1)

        let items = try fixture.items().sorted { $0.timestamp > $1.timestamp }
        #expect(items.first?.displayPreviewText == "newer clip")
    }

    @Test("maxCollectionFiles leaves extra shared .pesto files sealed in the inbox until confirmed or declined")
    func whenMultipleCollectionFilesDrainWithLimit_thenExtrasStayInInbox() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        let first = try #require(InboxItem.collectionFile(Data("first-pesto-archive".utf8)))
        let second = try #require(InboxItem.collectionFile(Data("second-pesto-archive".utf8)))
        try fixture.inbox.deposit(first)
        try fixture.inbox.deposit(second)

        let firstReport = await fixture.drain.run(into: fixture.service, maxCollectionFiles: 1)
        #expect(firstReport.pendingCollectionFiles.count == 1)
        #expect(firstReport.kept == 1)
        // Both stay sealed on disk until the first is confirmed or declined.
        #expect(fixture.inbox.pendingFiles().count == 2)

        let firstFile = try #require(firstReport.pendingCollectionFiles.first)
        // Skipping the already-staged file avoids offering it twice at once.
        let skippedReport = await fixture.drain.run(
            into: fixture.service, maxCollectionFiles: 0, skippingCollectionFileNames: [firstFile.fileName]
        )
        #expect(skippedReport.pendingCollectionFiles.isEmpty)
        #expect(fixture.inbox.pendingFiles().count == 2)

        // Confirming or declining removes only the handled file, then the next drain offers the second.
        fixture.inbox.remove(named: firstFile.fileName)
        #expect(fixture.inbox.pendingFiles().count == 1)

        let secondReport = await fixture.drain.run(into: fixture.service, maxCollectionFiles: 1)
        #expect(secondReport.pendingCollectionFiles.count == 1)
        #expect(secondReport.kept == 0)
        let secondFile = try #require(secondReport.pendingCollectionFiles.first)
        fixture.inbox.remove(named: secondFile.fileName)
        #expect(fixture.inbox.pendingFiles().isEmpty)

        let payloads = Set(firstReport.collectionFiles + secondReport.collectionFiles)
        #expect(payloads == [Data("first-pesto-archive".utf8), Data("second-pesto-archive".utf8)])
        #expect(InboxPolicy.collectionFileTypeIdentifier == CollectionFileType.identifier)
    }

    @Test("a temporarily unreadable inbox file is kept for retry rather than discarded")
    func whenInboxFileIsTemporarilyUnreadable_thenFileIsKept() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }

        let url = try fixture.inbox.deposit(#require(InboxItem.text("locked while draining")))
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path) }

        let blockedReport = await fixture.drain.run(into: fixture.service)
        #expect(blockedReport.kept == 1)
        #expect(blockedReport.discarded == 0)
        #expect(fixture.inbox.pendingFiles().count == 1)

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        let recoveredReport = await fixture.drain.run(into: fixture.service)
        #expect(recoveredReport.added == 1)
        #expect(recoveredReport.discarded == 0)
        #expect(fixture.inbox.pendingFiles().isEmpty)
    }

    @Test("shared items file into unlocked manual collections and ignore locked or smart ones (UX 24)")
    func whenSharedWithCollectionID_thenFilesOnlyIntoUnlockedManual() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let context = ModelContext(fixture.container)
        let work = Pinboard(name: "Work", symbolName: "folder", colorHex: "#007AFF", sortOrder: 0)
        let locked = Pinboard(name: "Private", symbolName: "lock", colorHex: "#FF3B30", sortOrder: 1)
        let smart = Pinboard(
            name: "Smart", symbolName: "sparkles", colorHex: "#34C759", sortOrder: 2,
            isSmart: true, smartPredicateData: Data()
        )
        context.insert(work)
        context.insert(locked)
        context.insert(smart)
        try context.save()

        let snapshot = try ShareCollectionsSnapshot.build(in: context, lockedIDs: [locked.id])
        #expect(snapshot.entries.map(\.id) == [work.id])

        // Existing clip filed inside a locked collection must never be pulled into an unlocked collection by a
        // duplicate shared item.
        try await fixture.service.ingest(
            InboxDrain.capture(of: #require(InboxItem.text("already locked")), now: .now),
            collectionID: locked.id
        )

        try fixture.inbox.deposit(#require(InboxItem.text("work clip")).intoCollection(work.id))
        try fixture.inbox.deposit(#require(InboxItem.text("locked target")).intoCollection(locked.id))
        try fixture.inbox.deposit(#require(InboxItem.text("smart target")).intoCollection(smart.id))
        try fixture.inbox.deposit(#require(InboxItem.text("already locked")).intoCollection(work.id))

        let report = await fixture.drain.run(into: fixture.service, lockedCollections: [locked.id])
        await fixture.service.waitForBackgroundWork()

        #expect(report.added == 4)
        let items = try fixture.items()
        let workClip = try #require(items.first { $0.displayPreviewText == "work clip" })
        let lockedClip = try #require(items.first { $0.displayPreviewText == "locked target" })
        let smartClip = try #require(items.first { $0.displayPreviewText == "smart target" })
        let existingLocked = try #require(items.first { $0.displayPreviewText == "already locked" })
        #expect(workClip.collectionID == work.id)
        #expect(lockedClip.collectionID == nil)
        #expect(smartClip.collectionID == nil)
        #expect(existingLocked.collectionID == locked.id)
    }

    /// A planted file over the text limit, which `seal` itself refuses to make.
    private static func sealUnchecked(_ item: InboxItem, to key: InboxPublicKey) throws -> Data {
        let fitting = InboxItem(typeIdentifier: item.typeIdentifier, payload: Data("x".utf8), createdAt: item.createdAt)
        _ = try InboxEnvelope.seal(fitting, to: key)
        var sender = try HPKE.Sender(
            recipientKey: Curve25519.KeyAgreement.PublicKey(rawRepresentation: key.rawRepresentation),
            ciphersuite: .Curve25519_SHA256_ChachaPoly, info: Data("pesto.inbox.v1".utf8)
        )
        let header = Data("PESTOINB".utf8) + Data([1]) + key.keyID + Data(sender.encapsulatedKey)
        return try header + Data(sender.seal(item.plaintext(), authenticating: header))
    }
}
