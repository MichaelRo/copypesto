// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore
#if os(macOS)
import AppKit
#endif

private final class BlockingSourceAppResolver: SourceAppResolving, @unchecked Sendable {
    private let lock = NSLock()
    private var arrived: CheckedContinuation<Void, Never>?
    private var release: CheckedContinuation<Void, Never>?
    private var hasArrived = false
    private var isReleased = false

    func waitUntilArrived() async {
        await withCheckedContinuation { continuation in
            let ready: Bool = lock.withLock {
                if hasArrived { return true }
                arrived = continuation
                return false
            }
            if ready { continuation.resume() }
        }
    }

    func unblock() {
        let cont: CheckedContinuation<Void, Never>? = lock.withLock {
            isReleased = true
            let c = release
            release = nil
            return c
        }
        cont?.resume()
    }

    func resolve(bundleID: String) async -> SourceAppRecord {
        let waitingArrived: CheckedContinuation<Void, Never>? = lock.withLock {
            hasArrived = true
            let c = arrived
            arrived = nil
            return c
        }
        waitingArrived?.resume()
        await withCheckedContinuation { continuation in
            let done: Bool = lock.withLock {
                if isReleased { return true }
                release = continuation
                return false
            }
            if done { continuation.resume() }
        }
        return SourceAppRecord(
            bundleID: bundleID,
            displayName: "BlockedApp",
            iconData: Data(),
            dominantColorHex: "#000000"
        )
    }
}

private final class BackupGate: @unchecked Sendable {
    private let lock = NSLock()
    private let sem = DispatchSemaphore(value: 0)
    private var armed = false
    private var reached = false

    func arm() {
        lock.withLock {
            armed = true
            reached = false
        }
    }

    func disarm() {
        lock.withLock { armed = false }
    }

    var wasReached: Bool {
        lock.withLock { reached }
    }

    func enterIfArmed() {
        let shouldWait = lock.withLock { () -> Bool in
            guard armed else { return false }
            reached = true
            return true
        }
        if shouldWait { sem.wait() }
    }

    func release() {
        sem.signal()
    }
}

@Suite("Clear History, retention, search sealing, clock setback, and backup races")
@MainActor
struct ClearHistoryLockAndBackupTests {
    private func copy(_ text: String, into service: StorageService, bundleID: String? = nil) async throws {
        let data = Data(text.utf8)
        let hash = Data(SHA256.hash(data: data)).hexString
        try await service.ingest(PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text",
            payload: data,
            payloadString: text,
            frontmostBundleID: bundleID,
            timestamp: .now,
            contentHash: hash
        ))
    }

    // MARK: COR-008

    @Test("Clear History removes clips whose collection was deleted locally, while Undo still refiles them")
    func whenCollectionDeletedLocally_thenClearHistoryRemovesItsClipsAndUndoStillRefiles() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing())
        let context = ModelContext(container)

        let board = Pinboard(name: "Project", symbolName: "folder", colorHex: "#2F7A49", sortOrder: 0)
        context.insert(board)
        try context.save()

        try await copy("filed clip", into: service)
        let clip = try #require(try context.fetch(FetchDescriptor<ClipboardItem>()).first)
        clip.collectionID = board.id
        try context.save()

        // While collection exists, Clear History keeps the clip (SEC-015).
        #expect(try await service.nonPinnedCount(in: .all) == 0)
        #expect(try await service.clearNonPinned(in: .all).isEmpty)
        #expect(try context.fetchCount(FetchDescriptor<ClipboardItem>()) == 1)

        // Deleting the collection leaves collectionID for Undo; Undo still refiles the clip.
        _ = try await service.deleteCollection(id: board.id)
        #expect(try await service.nonPinnedCount(in: .all) == 1)
        _ = try await service.undo()
        #expect(try context.fetchCount(FetchDescriptor<Pinboard>()) == 1)
        #expect(try await service.nonPinnedCount(in: .all) == 0)

        // Delete again and clear history: orphaned clip is now removed.
        _ = try await service.deleteCollection(id: board.id)
        let cleared = try await service.clearNonPinned(in: .all)
        #expect(cleared.count == 1)
        #expect(try context.fetchCount(FetchDescriptor<ClipboardItem>()) == 0)
    }

    @Test("Retention removes clips whose collection was deleted via sync")
    func whenCollectionDeletedBySync_thenRetentionAndClearIncludeItsClips() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing())
        let context = ModelContext(container)

        let board = Pinboard(name: "Synced", symbolName: "folder", colorHex: "#2F7A49", sortOrder: 0)
        context.insert(board)
        try context.save()
        try await copy("orphaned by sync", into: service)
        let clip = try #require(try context.fetch(FetchDescriptor<ClipboardItem>()).first)
        clip.collectionID = board.id
        try context.save()

        let stamp = SyncStamp(wallMillis: SyncStamp.millis(.now) + 1000, counter: 1, deviceID: "mac-b")
        let gone = SyncTombstoneRecord(id: board.id, kind: .collection, plainHash: nil)
        _ = try await service.applySync([
            SyncRecord(kind: .tombstone, sequence: 1, stamp: stamp, metadata: SyncRecord.encode(gone))
        ])
        #expect(try context.fetchCount(FetchDescriptor<Pinboard>()) == 0)

        let removed = try await service.applyRetention(at: .now) { snapshot in
            snapshot.candidates.map(\.0)
        }
        #expect(removed == 1)
        #expect(try context.fetchCount(FetchDescriptor<ClipboardItem>()) == 0)
    }

    // MARK: SEC-013

    @Test("Clear History cancels an in-flight ingest so the copy is not saved afterwards")
    func whenClearNonPinnedRunsDuringIngest_thenInFlightIngestCancelsAndStoreStaysEmpty() async throws {
        let resolver = BlockingSourceAppResolver()
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(
            modelContainer: container,
            environment: .testing { $0.sourceApps = resolver }
        )

        let ingestTask = Task {
            try await copy("in-flight secret", into: service, bundleID: "com.example.app")
        }
        await resolver.waitUntilArrived()
        _ = try await service.clearNonPinned(in: .all)
        resolver.unblock()

        do {
            try await ingestTask.value
            Issue.record("Expected in-flight ingest to throw CancellationError after clearNonPinned")
        } catch is CancellationError {
            // Expected
        }
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<ClipboardItem>()) == 0)
    }

    #if os(macOS)
    @Test("Clear History invalidates cached barcode results for cleared clips")
    func whenClearNonPinnedRuns_thenBarcodeCacheIsInvalidated() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing())
        try await copy("ordinary clip", into: service)
        let item = try #require(try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).first)
        let png = try #require(NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            return true
        }.tiffRepresentation)
        _ = await BarcodeDetector.detect(id: item.id, contentHash: item.contentHash) { png }
        #expect(BarcodeDetector.cached(id: item.id, contentHash: item.contentHash) != nil)

        _ = try await service.clearNonPinned(in: .all)
        #expect(BarcodeDetector.cached(id: item.id, contentHash: item.contentHash) == nil)
    }
    #endif

    // MARK: SEC-015

    @Test("ClearRange confirmation message names both pinned clips and clips in collections")
    func whenClearRangeFormatsConfirmation_thenPinnedAndCollectionsAreBothNamed() {
        for range in ClearRange.allCases {
            let text = range.confirmationMessage
            #expect(text.contains("Pinned clips"))
            #expect(text.contains("clips in collections"))
        }
    }

    // MARK: SEC-010

    @Test("Recent searches are sealed on disk, never written to preferences, and cleared by Clear History")
    func whenSearchRecorded_thenSealedOnDiskNotInDefaultsAndClearedByClearNonPinned() async throws {
        let suiteName = "net.copypesto.tests.sec010.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-sec010-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent(SearchHistoryStore.fileName)
        let store = SearchHistoryStore(fileURL: fileURL) {
            UserDefaults(suiteName: suiteName)?.removeObject(forKey: SearchHistory.defaultsKey)
        }

        // Legacy plaintext preference is deleted rather than migrated forward.
        defaults.set("legacy plaintext query", forKey: SearchHistory.defaultsKey)
        #expect(store.load().isEmpty)
        #expect(defaults.string(forKey: SearchHistory.defaultsKey) == nil)

        let query = "Offer for J. Smith, 140k base"
        store.record(query)
        #expect(store.load() == [query])
        #expect(defaults.string(forKey: SearchHistory.defaultsKey) == nil)
        let onDisk = try Data(contentsOf: fileURL)
        #expect(onDisk.range(of: Data(query.utf8)) == nil)

        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(
            modelContainer: container,
            environment: .testing { $0.searchHistory = store }
        )
        _ = try await service.clearNonPinned(in: .all)
        #expect(store.load().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
    }

    // MARK: SEC-022

    @Test("Clock setback locks HistoryLockPolicy, AuthenticationGrace, WidgetSnapshot, and QuickInsertSet")
    func whenClockMovesBackward_thenLockAndGraceEngageImmediately() {
        let unlocked = Date(timeIntervalSinceReferenceDate: 1_000_000)
        let earlier = unlocked.addingTimeInterval(-86_400)

        #expect(HistoryLockPolicy.isLocked(enabled: true, timeoutMinutes: 5, lastUnlock: unlocked, now: earlier))

        let grace = AuthenticationGrace()
        grace.record(now: unlocked)
        #expect(!grace.isActive(window: 300, now: earlier))

        let snapshot = WidgetSnapshot(
            createdAt: unlocked,
            theme: .brand,
            clips: [],
            pinned: [],
            isLocked: false,
            expiresAt: unlocked.addingTimeInterval(300)
        )
        #expect(snapshot.isLockedAt(earlier))

        let set = QuickInsertSet(
            createdAt: unlocked,
            entries: [],
            isLocked: false,
            expiresAt: unlocked.addingTimeInterval(300)
        )
        #expect(set.isLockedAt(earlier))
    }

    // MARK: SEC-025

    #if os(macOS)
    @Test("Clear Everything with Delete Backup leaves no backup file even when a backup is in flight")
    func whenClearEverythingRacesInFlightBackup_thenNoStaleBackupSurvivesAndNextBackupSucceeds() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let storage = StorageService(modelContainer: container, environment: .testing())
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-sec025-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = ThrowawayDefaults.make()
        let gate = BackupGate()
        let backup = AutoBackupService(
            container: container,
            settings: AutoBackupSettings(defaults: defaults),
            keyStore: BackupKeyStore(secrets: MemorySecrets()),
            defaults: defaults,
            deviceID: { "mac-a" },
            macName: { "Test Mac" },
            isPersistentStore: true,
            verifyWritten: { _, _ in gate.enterIfArmed() }
        )
        for idx in 0..<12 {
            try await copy("clip-\(idx)", into: storage)
        }
        _ = try await backup.enable(
            passphrase: "correct horse battery staple", folder: folder, includeSensitive: false,
            automatic: false, iterations: 1000
        )

        gate.arm()
        let inFlight = Task { await backup.backUpNow() }
        for _ in 0..<200 where !gate.wasReached {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(gate.wasReached)

        let clearTask = Task { await backup.afterClearEverything(deleteBackup: true) }
        try await Task.sleep(for: .milliseconds(50))
        gate.release()
        _ = await inFlight.value
        await clearTask.value

        let remaining = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasSuffix(".pestobackup") }
        #expect(remaining.isEmpty)

        gate.disarm()
        let context = ModelContext(container)
        for item in try context.fetch(FetchDescriptor<ClipboardItem>()) {
            context.delete(item)
        }
        try context.save()
        try await copy("a fresh start", into: storage)
        guard case .written = await backup.backUpNow() else {
            Issue.record("Expected next backup after Clear + Delete Backup to succeed without shrink refusal")
            return
        }
    }

    @Test("Clear Everything keeping backup preserves pause when racing an in-flight backup")
    func whenClearEverythingKeepsBackupDuringInFlightRun_thenPauseStaysIntact() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let storage = StorageService(modelContainer: container, environment: .testing())
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-sec025-keep-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = ThrowawayDefaults.make()
        let gate = BackupGate()
        let settings = AutoBackupSettings(defaults: defaults)
        let backup = AutoBackupService(
            container: container,
            settings: settings,
            keyStore: BackupKeyStore(secrets: MemorySecrets()),
            defaults: defaults,
            deviceID: { "mac-a" },
            macName: { "Test Mac" },
            isPersistentStore: true,
            verifyWritten: { _, _ in gate.enterIfArmed() }
        )
        try await copy("keep me", into: storage)
        _ = try await backup.enable(
            passphrase: "correct horse battery staple", folder: folder, includeSensitive: false,
            automatic: false, iterations: 1000
        )

        gate.arm()
        let inFlight = Task { await backup.backUpNow() }
        for _ in 0..<200 where !gate.wasReached {
            try await Task.sleep(for: .milliseconds(10))
        }
        let clearTask = Task { await backup.afterClearEverything(deleteBackup: false) }
        try await Task.sleep(for: .milliseconds(50))
        gate.release()
        _ = await inFlight.value
        await clearTask.value

        #expect(settings.pausedAfterClear)
    }
    #endif

    // MARK: COR-015

    @Test("Restoring an older backup preserves a clip brought back via Undo after that backup")
    func whenClipUndoneAfterBackup_thenRestoringBackupKeepsClipAndInsertsNoTombstone() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing())
        try await copy("the address I need", into: service)
        let context = ModelContext(container)
        let item = try #require(try context.fetch(FetchDescriptor<ClipboardItem>()).first)
        let id = item.id

        _ = try await service.deleteItems(ids: [id], reason: .user)
        let export = try await service.backupRecords(includeSensitive: false)
        #expect(export.summary.tombstones == 1)

        _ = try await service.undo()
        #expect(try context.fetchCount(FetchDescriptor<ClipboardItem>()) == 1)

        let key = BackupKey.generate()
        let header = try BackupFile.makeHeader(key: key, passphrase: "p", iterations: 1000)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cor015-\(UUID().uuidString).pestobackup")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try BackupFile.StreamingWriter(url: url, key: key, header: header)
        for record in export.records {
            try writer.append(record)
        }
        _ = try writer.finish(origin: BackupOrigin(sequence: 1, deviceID: "mac-a", createdAt: .now))

        let summary = try await service.restore(BackupFile.verify(url: url, credential: .passphrase("p")))
        #expect(summary.removedByTombstone == 0)
        #expect(try context.fetchCount(FetchDescriptor<ClipboardItem>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<DeletedItemTombstone>()) == 0)
    }
}
