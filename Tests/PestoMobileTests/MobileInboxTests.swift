// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore
@testable import PestoMobile

extension MobilePasteboardGlobals {
    @Suite("The app adds what was shared to it")
    @MainActor
    struct MobileInboxTests {
        private let secret = "ghp_8fK2mQ9xLr4TzW7nB1vC6yH3sJ5dE0aGpU2i"

        private func temporaryInbox() throws -> SharedInbox {
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("pesto-mobile-inbox-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            return SharedInbox(root: root)
        }

        @Test("becoming active publishes the key, and what the extension saved then becomes clips, a secret masked")
        func whenActive_thenSharedTextBecomesClips() async throws {
            let library = try await MobileTestLibrary()
            let inbox = try temporaryInbox()
            defer { try? FileManager.default.removeItem(at: inbox.root) }
            let keys = InboxKeyStore(secrets: MemorySecrets())

            #expect(throws: InboxError.noKey) { try inbox.deposit(#require(InboxItem.text("before Pesto ran"))) }
            _ = await library.state.drainInbox(inbox, keys: keys)
            #expect(try inbox.publishedKey() != nil)

            try inbox.deposit(#require(InboxItem.text("shared from Safari")))
            try inbox.deposit(#require(InboxItem.text(secret)))
            let report = try #require(await library.state.drainInbox(inbox, keys: keys))
            try await library.refreshed()

            #expect(report.added == 2)
            #expect(inbox.pendingFiles().isEmpty)
            #expect(library.store.items.contains { $0.displayPreviewText == "shared from Safari" })
            let hidden = try #require(library.store.items.first { $0.sensitivityRaw != nil })
            #expect(!hidden.gridPreview.contains(secret))
            #expect(library.state.notice == nil)
        }

        @Test("a file that will not open is removed and the person is told")
        func whenAFileDoesNotOpen_thenItIsRemovedAndReported() async throws {
            let library = try await MobileTestLibrary()
            let inbox = try temporaryInbox()
            defer { try? FileManager.default.removeItem(at: inbox.root) }
            let keys = InboxKeyStore(secrets: MemorySecrets())
            _ = await library.state.drainInbox(inbox, keys: keys)
            try FileManager.default.createDirectory(at: inbox.directory, withIntermediateDirectories: true)
            try Data("not sealed".utf8).write(
                to: inbox.directory.appendingPathComponent("x").appendingPathExtension(AppIdentity.inboxFileExtension)
            )

            let report = try #require(await library.state.drainInbox(inbox, keys: keys))

            #expect(report.discarded == 1)
            #expect(inbox.pendingFiles().isEmpty)
            #expect(library.state.notice?.isProblem == true)
        }

        @Test("share collections snapshot writes unlocked manual collections, files inbox items, and clears")
        func whenShareCollectionsWrittenAndCleared_thenUnlockedManualCollectionsDrain() async throws {
            let library = try await MobileTestLibrary()
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("pesto-share-cols-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: root) }

            let secrets = MemorySecrets()
            let file = SealedGroupFile(root: root, format: .shareCollections)
            let keys = SharedFileKeyStore(secrets: secrets, account: AppIdentity.shareKeyAccount)
            library.state.shareCollectionsOverride = ShareCollectionsTarget(file: file, keys: keys)

            let container = try #require(library.state.historyContainer)
            let context = ModelContext(container)
            let manual = Pinboard(name: "Receipts", symbolName: "doc.text", colorHex: "#2F8B4C", sortOrder: 0)
            let smart = Pinboard(
                name: "Smart Links", symbolName: "link", colorHex: "#2F8B4C", sortOrder: 1,
                isSmart: true, smartPredicateData: Data()
            )
            context.insert(manual)
            context.insert(smart)
            try context.saveOrRollback()

            library.state.writeShareCollections()
            await library.state.shareCollectionsSettled()
            let key = try #require(try keys.key())
            let snapshot = try file.read(ShareCollectionsSnapshot.self, with: key)
            #expect(snapshot.entries.map(\.name) == ["Receipts"])
            #expect(snapshot.entries.map(\.id) == [manual.id])

            // Verify draining an inbox item carrying that collectionID files the clip into Receipts.
            let inbox = try temporaryInbox()
            defer { try? FileManager.default.removeItem(at: inbox.root) }
            let inboxKeys = InboxKeyStore(secrets: MemorySecrets())
            _ = await library.state.drainInbox(inbox, keys: inboxKeys)
            let item = try #require(InboxItem.text("Coffee $4.50")).intoCollection(manual.id)
            try inbox.deposit(item)
            _ = await library.state.drainInbox(inbox, keys: inboxKeys)
            try await library.refreshed()
            let saved = try #require(library.store.items.first { $0.displayPreviewText == "Coffee $4.50" })
            #expect(saved.collectionID == manual.id)

            // Locking a collection removes it immediately from share-collections.pestoshare.
            let priorLocked = AppDefaults.store.value(for: Setting.lockedCollections)
            defer { AppDefaults.store.set(priorLocked, forKey: Setting.lockedCollections.name) }
            #expect(await library.state.setCollection(manual.id, locked: true))
            await library.state.shareCollectionsSettled()
            #expect(!file.exists)

            // Clear History must also keep the share collections snapshot absent.
            await library.state.clearHistory()
            #expect(!file.exists)
        }
    }
}
