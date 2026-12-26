// SPDX-License-Identifier: MIT
import AppKit
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Main-thread offload, history batching, URL/undo/temp/backup hardening", .serialized)
struct MainThreadOffloadAndMiscTests {
    @Test("StorageWork.offMain runs StorageService off the main thread even when awaited from MainActor")
    @MainActor
    func whenStorageWorkOffMainCalledFromMainActor_thenRunsOffMainThread() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container)
        let ranOnMain = await StorageWork.offMain {
            await service.isRunningOnMainThread()
        }
        #expect(ranOnMain == false)
    }

    @Test("hidden HistoryStore refreshes after quiet period when >200 saves arrive so show does not fetch")
    @MainActor
    func whenHiddenStoreOverflows_thenQuietRefreshRunsBeforeShow() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container)
        try await service.ingest(PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: Data("seed".utf8), payloadString: "seed",
            timestamp: Date(timeIntervalSince1970: 500), contentHash: "seed-hash"
        ))
        let store = HistoryStore(container: container, quietRefreshDelay: .milliseconds(120))
        store.setVisible(true)
        store.setVisible(false)
        let fetchesBefore = store.fetchCount

        for index in 1...205 {
            let text = "burst-\(index)"
            try await service.ingest(PasteboardCapture(
                typeIdentifier: "public.utf8-plain-text", payload: Data(text.utf8), payloadString: text,
                timestamp: Date(timeIntervalSince1970: Double(1000 + index)), contentHash: "h-\(index)"
            ))
        }
        try await Task.sleep(for: .milliseconds(500))

        #expect(store.fetchCount == fetchesBefore + 1, "quiet-period refresh should run while hidden")
        let fetchesAfterQuiet = store.fetchCount
        store.setVisible(true)
        #expect(store.fetchCount == fetchesAfterQuiet, "subsequent show should not re-fetch")
        #expect(store.items.count == 206)
    }

    @Test("hidden HistoryStore skips quiet-period refresh while locked")
    @MainActor
    func whenHiddenStoreLocked_thenQuietRefreshIsSkipped() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container)
        let store = HistoryStore(container: container, quietRefreshDelay: .milliseconds(80), isHistoryLocked: { true })
        store.setVisible(true)
        store.setVisible(false)
        let fetchesBefore = store.fetchCount

        for index in 1...205 {
            let text = "locked-\(index)"
            try await service.ingest(PasteboardCapture(
                typeIdentifier: "public.utf8-plain-text", payload: Data(text.utf8), payloadString: text,
                timestamp: Date(timeIntervalSince1970: Double(1000 + index)), contentHash: "lh-\(index)"
            ))
        }
        try await Task.sleep(for: .milliseconds(300))

        #expect(store.fetchCount == fetchesBefore)
    }

    @Test("HistoryIndex batch upsert preserves descending timestamp order and runs fast over 5000 rows")
    @MainActor
    func whenBatchUpserting200ItemsOver5000Rows_thenOrderPreservedAndFast() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        var initial: [ClipboardItem] = []
        initial.reserveCapacity(5000)
        for index in 0..<5000 {
            let item = ClipboardItem(
                type: .text, previewText: "row \(index)", contentHash: "h-\(index)", byteSize: 10,
                deviceID: "d", sequenceNumber: Int64(index)
            )
            item.timestamp = Date(timeIntervalSince1970: Double(10_000 + index))
            context.insert(item)
            initial.append(item)
        }
        try context.save()
        var index = HistoryIndex(items: initial)

        var batch: [ClipboardItem] = []
        for idx in 0..<100 {
            initial[idx].timestamp = Date(timeIntervalSince1970: Double(20_000 + idx))
            batch.append(initial[idx])
        }
        for idx in 0..<100 {
            let fresh = ClipboardItem(
                type: .text, previewText: "new \(idx)", contentHash: "n-\(idx)", byteSize: 10,
                deviceID: "d", sequenceNumber: Int64(6000 + idx)
            )
            fresh.timestamp = Date(timeIntervalSince1970: Double(15_000 + idx))
            context.insert(fresh)
            batch.append(fresh)
        }
        try context.save()

        let started = ContinuousClock.now
        let changed = index.apply(upserting: batch)
        let elapsed = ContinuousClock.now - started
        let elapsedMs = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15

        #expect(changed)
        #expect(index.count == 5100)
        for pos in 1..<index.rows.count {
            #expect(index.rows[pos - 1].timestamp >= index.rows[pos].timestamp)
        }
        let onCI = ProcessInfo.processInfo.environment["CI"] != nil
        if !onCI {
            #expect(elapsedMs < 100, "batch upsert took \(elapsedMs) ms")
        }
    }

    @Test("privacySnapshot measures the folder and CollectionStore clears matching tombstones")
    @MainActor
    func whenPrivacySnapshotAndCollectionInsertRun_thenBytesOnDiskAndTombstoneClearWork() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container)
        let one = Data("hello world".utf8)
        let two = Data(repeating: 0x41, count: 256)
        try await service.ingest(PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: one, payloadString: "hello world",
            contentHash: "b1"
        ))
        try await service.ingest(PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: two, payloadString: String(repeating: "A", count: 256),
            contentHash: "b2"
        ))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(count: 50_000).write(to: folder.appendingPathComponent("clips.store"))
        let snapshot = try await service.privacySnapshot(folder: folder)
        #expect(snapshot.bytesOnDisk >= 50_000)

        let context = ModelContext(container)
        let boardID = UUID()
        context.insert(DeletedItemTombstone(id: boardID, deletedAt: .now))
        try context.save()
        let board = Pinboard(
            id: boardID,
            name: "Snippets",
            symbolName: "curlybraces",
            colorHex: "#2D7D46",
            sortOrder: 0
        )
        try CollectionStore(context: context, undoHistory: nil, isLocked: { false }).insert(
            .create,
            [board],
            clearingTombstones: true
        )

        let remainingTombstones = try context.fetch(
            FetchDescriptor<DeletedItemTombstone>(predicate: #Predicate { $0.id == boardID })
        )
        #expect(remainingTombstones.isEmpty)
    }

    @Test("StorageWork.rankSemantic pages clips off the main thread and ranks matching embeddings")
    @MainActor
    func whenRankSemanticPagesAcrossClips_thenMatchesReturnedSorted() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let targetVec: [Float] = [1, 0, 0, 0]
        let nearVec: [Float] = [0.95, 0.31, 0, 0]
        let farVec: [Float] = [0, 1, 0, 0]
        func encode(_ floats: [Float]) -> Data {
            floats.withUnsafeBufferPointer { Data(buffer: $0) }
        }
        var bestID = UUID()
        var nearID = UUID()
        for idx in 0..<60 {
            let item = ClipboardItem(
                type: .text, previewText: "doc \(idx)", contentHash: "sem-\(idx)", byteSize: 8,
                deviceID: "d", sequenceNumber: Int64(idx)
            )
            if idx == 5 {
                item.embeddingData = encode(targetVec)
                bestID = item.id
            } else if idx == 55 {
                item.embeddingData = encode(nearVec)
                nearID = item.id
            } else {
                item.embeddingData = encode(farVec)
            }
            context.insert(item)
        }
        try context.save()

        let ranked = await StorageWork.rankSemantic(queryEmbedding: encode(targetVec), in: container, pageSize: 20)
        #expect(ranked == [bestID, nearID])
    }

    @Test("unreadable smart rules are detected and preserved on save")
    func whenSmartRulesUnreadable_thenCompiledRuleSetNilAndSavePreservesData() {
        let futurePayload = Data("{\"version\":99,\"futureOp\":\"magic\"}".utf8)
        let board = Pinboard(
            name: "Future", symbolName: "sparkles", colorHex: "#2D7D46", sortOrder: 0,
            isSmart: true, smartPredicateData: futurePayload
        )
        #expect(board.compiledRuleSet == nil)
        #expect(board.hasUnreadableSmartRules == true)
        #expect(board.isSnippetsSmartCollection == false)

        let starter = PredicateRuleSet(
            combinator: .and,
            groups: [PredicateRuleSet.Group(
                combinator: .and,
                rules: [PredicateRule(field: .type, op: .equals, value: .string("text"))]
            )]
        )
        let preserved = SmartCollectionSavePolicy.predicateData(
            isSmart: true, preservingUnreadableData: futurePayload, editedRuleSet: starter
        )
        #expect(preserved == futurePayload)

        let switchedToStatic = SmartCollectionSavePolicy.predicateData(
            isSmart: false, preservingUnreadableData: futurePayload, editedRuleSet: starter
        )
        #expect(switchedToStatic == nil)
    }

    @Test("URLCanonicalizer keeps percent-encoded %2B intact when removing tracking parameters")
    func whenURLHasPercent2BAndTrackingParam_thenPercent2BPreserved() throws {
        let raw = try #require(URL(string: "https://example.com/search?q=c%2B%2B&utm_source=newsletter"))
        let canonical = URLCanonicalizer.canonicalize(raw)
        #expect(canonical.absoluteString == "https://example.com/search?q=c%2B%2B")
    }

    @Test("EntityDetector encodes &, #, and + inside Apple Maps address URLs")
    func whenAddressHasReservedCharacters_thenActionURLEncodesThem() throws {
        let url = try #require(EntityDetector.Entity.address("123 Main St & 2nd Ave #4 + B").actionURL)
        let query = try #require(url.query)
        #expect(query.contains("%26"))
        #expect(query.contains("%23"))
        #expect(query.contains("%2B"))
        #expect(!query.contains("&2nd"))
        #expect(url.fragment == nil)
    }

    @Test("UndoHistory clears stale redo stack even when an oversized entry is rejected")
    func whenOversizedEntryRecorded_thenRedoStackCleared() throws {
        let history = UndoHistory(maxHeldBytes: 10_000)
        history.record(UndoEntry(.collectionDeleted(PinboardSnapshot(name: "small"))))
        let undone = try #require(history.takeUndo())
        history.pushRedo(undone)
        #expect(history.redoLabel != nil)

        let kept = history.record(UndoEntry(.collectionDeleted(PinboardSnapshot(
            name: "huge", smartPredicateData: Data(count: 20_000)
        ))))
        #expect(kept == false)
        #expect(history.redoLabel == nil, "stale redo must be dropped even when oversized action is not undoable")
    }

    @Test("PestoTempFolders removes import and paste leftovers at launch and skips them while importing")
    func whenSweepingTempFolders_thenImportLeftoversRemovedUnlessImportActive() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-test-sweep-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let importDir = root.appendingPathComponent("pesto-import-abc", isDirectory: true)
        let pasteDir = root.appendingPathComponent("pesto-paste-def", isDirectory: true)
        let qlDir = root.appendingPathComponent("pesto-ql-123", isDirectory: true)
        let unrelatedDir = root.appendingPathComponent("other-app-folder", isDirectory: true)
        for dir in [importDir, pasteDir, qlDir, unrelatedDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        PestoTempFolders.withActiveImport {
            PestoTempFolders.sweep(in: root)
        }
        #expect(!FileManager.default.fileExists(atPath: qlDir.path))
        #expect(FileManager.default.fileExists(atPath: importDir.path))
        #expect(FileManager.default.fileExists(atPath: pasteDir.path))
        #expect(FileManager.default.fileExists(atPath: unrelatedDir.path))

        PestoTempFolders.sweep(in: root)
        #expect(!FileManager.default.fileExists(atPath: importDir.path))
        #expect(!FileManager.default.fileExists(atPath: pasteDir.path))
        #expect(FileManager.default.fileExists(atPath: unrelatedDir.path))
    }

    @Test("SystemPasteboard serializes concurrent writes and reads without crashing")
    func whenConcurrentPasteboardWritesAndReads_thenNoCrash() async {
        let name = NSPasteboard.Name("net.copypesto.test.concurrent.\(UUID().uuidString)")
        let lock = NSRecursiveLock()
        let reader = SystemPasteboard(NSPasteboard(name: name), lock: lock)
        defer { reader.withBoard { $0.releaseGlobally() } }

        let deadline = Date().addingTimeInterval(0.35)
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                var counter = 0
                while Date() < deadline {
                    reader.withBoard { pb in
                        pb.clearContents()
                        pb.setString("v-\(counter)", forType: .string)
                    }
                    counter += 1
                }
            }
            for _ in 0..<2 {
                group.addTask {
                    while Date() < deadline {
                        _ = reader.changeCount
                        _ = reader.types()
                        _ = reader.string(forType: .string)
                    }
                }
            }
        }
        #expect(reader.changeCount >= 0)
    }

    @Test("BackupFile.StreamingWriter handles parallel appends without index or write races")
    func whenStreamingWriterAppendedInParallel_thenBackupVerifiesAndContainsAllRecords() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-test-parallel-backup-\(UUID().uuidString).pestobackup")
        defer { try? FileManager.default.removeItem(at: url) }
        let key = BackupKey.generate()
        let header = try BackupFile.makeHeader(key: key, passphrase: "correct horse battery staple", iterations: 1000)
        let writer = try BackupFile.StreamingWriter(url: url, key: key, header: header)

        let total = 24
        try await withThrowingTaskGroup(of: Void.self) { group in
            for idx in 0..<total {
                group.addTask {
                    let record = BackupRecord.settings(Data("record-\(idx)".utf8))
                    try writer.append(record)
                }
            }
            try await group.waitForAll()
        }
        let origin = BackupOrigin(sequence: 1, deviceID: "test-mac", createdAt: .now)
        _ = try writer.finish(origin: origin)

        let verified = try BackupFile.verify(url: url, credential: .passphrase("correct horse battery staple"))
        #expect(verified.manifest.recordCount == total)
    }

    @Test("PESTO_BENCH_FULL_ANALYSIS=1 enables readsPictureText in UI-test mode")
    func whenBenchFullAnalysisSet_thenReadsPictureTextEnabled() {
        let config = RuntimeConfiguration.parse(
            arguments: ["Pesto", "-UITestMode"],
            environment: ["PESTO_BENCH_FULL_ANALYSIS": "1"]
        )
        #expect(config.readsPictureText == true)
    }
}
