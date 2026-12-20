// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore
#if os(macOS)
import AppKit
#endif

@Suite("Sync batching, vault trust, PQ pinning, and watcher ownership")
@MainActor
struct SyncBatchingTrustAndWatcherTests {
    let layout = SyncFolderLayout(
        root: FileManager.default.temporaryDirectory.appendingPathComponent("pesto-pr4-\(UUID().uuidString)")
    )
    let time = TimeBox()

    private struct SitePair {
        let a: SyncSite
        let b: SyncSite
        let key: SyncKey
    }

    private func pair(timing: SyncFolderService.Timing? = nil) throws -> SitePair {
        let a = try SyncSite(name: "mac-a", layout: layout, time: time, timing: timing)
        let b = try SyncSite(name: "mac-b", layout: layout, time: time)
        let made = try SyncGroupManager.create(
            layout: layout, identity: a.identity, keyStore: a.keyStore, now: time.now
        )
        try b.keyStore.saveSyncKey(made.group.key, vaultID: made.group.vault.vaultID, epoch: 1)
        return SitePair(a: a, b: b, key: made.group.key)
    }

    private func settle(_ sites: SyncSite...) async {
        for _ in 0..<2 {
            for site in sites {
                time.advance()
                await site.service.syncNow()
            }
        }
    }

    private func waitForAnalysis(in container: ModelContainer) async throws {
        for _ in 0..<100 {
            let pending = try ModelContext(container).fetchCount(
                FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.analysisPending == true })
            )
            if pending == 0 { return }
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    // MARK: PERF-004 & SYN-010

    @Test("buildOutbox caps payload bytes per batch and drains all dirty clips across rounds")
    func whenOutboxExceedsByteBudget_thenBuildOutboxCapsPayloadAndDrainsAcrossRounds() async throws {
        let sites = try pair()
        let (a, key) = (sites.a, sites.key)
        let payloadSize = 512 * 1024
        for idx in 0..<10 {
            let text = "clip-\(idx)-" + String(repeating: "a", count: payloadSize)
            try await a.copy(text)
        }
        try await waitForAnalysis(in: a.container)
        let budget = 2 * 1024 * 1024
        var totalSent = 0
        var rounds = 0
        while rounds < 10 {
            let outbox = try await a.storage.buildOutbox(
                includeSensitive: false, syncKey: key, limit: 200, maxBytes: budget
            )
            if outbox.records.isEmpty { break }
            let batchBytes = outbox.records.reduce(0) { $0 + $1.payload.count }
                + outbox.blobs.values.reduce(0) { $0 + $1.count }
            #expect(batchBytes <= budget + 64 * 1024)
            totalSent += outbox.records.count
            try await a.storage.commitOutbox(outbox)
            rounds += 1
        }
        #expect(totalSent == 10)
        #expect(rounds >= 3)
    }

    @Test("compaction splits snapshot across segments under budget so joining devices read all clips")
    func whenCompactionExceedsBudget_thenSnapshotSplitsUnderLimitAndPeerReadsAll() async throws {
        var timing = SyncFolderService.Timing()
        timing.compactAfterSegments = 1
        timing.outboxByteBudget = 600 * 1024
        let sites = try pair(timing: timing)
        let (a, b) = (sites.a, sites.b)
        let count = 12
        for idx in 0..<count {
            let body = "snap-\(idx)-" + String(repeating: "z", count: 150 * 1024)
            try await a.copy(body)
        }
        try await waitForAnalysis(in: a.container)
        // Create two segments first so compaction triggers past compactAfterSegments = 1.
        try await a.copy("trigger-1")
        time.advance()
        await a.service.syncNow()
        try await a.copy("trigger-2")
        for _ in 0..<3 {
            time.advance()
            await a.service.syncNow()
        }
        let logDir = layout.log("mac-a")
        let files = try FileManager.default.contentsOfDirectory(atPath: logDir.path)
            .filter { $0.hasSuffix(".pestolog") }
        #expect(files.count >= 2)
        for name in files {
            let attrs = try FileManager.default.attributesOfItem(atPath: logDir.appendingPathComponent(name).path)
            let size = attrs[.size] as? Int ?? 0
            #expect(size <= SyncFolderService.maxSyncFileBytes)
        }
        await settle(b)
        #expect(try b.texts().count == count + 2, "B status: \(b.service.status)")
    }

    @Test("oversized segment file throws malformed instead of waiting forever")
    func whenSegmentExceedsMaxBytes_thenVerifyThrowsMalformedNotWaiting() async throws {
        let sites = try pair()
        let (a, b) = (sites.a, sites.b)
        await settle(a, b)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-oversized-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let huge = dir.appendingPathComponent("000000000001-000000000001.pestolog")
        FileManager.default.createFile(atPath: huge.path, contents: nil)
        let handle = try FileHandle(forWritingTo: huge)
        try handle.truncate(atOffset: UInt64(SyncFolderService.maxSyncFileBytes) + 1)
        try handle.close()
        let result = SyncFolderService.readBoundedRegularFileChecked(at: huge)
        if case .tooLarge = result {} else { Issue.record("Expected .tooLarge for oversized file") }

        let group = try #require(try SyncGroupManager.openGroup(layout: layout, keyStore: b.keyStore))
        await #expect(throws: SyncError.malformed("segment exceeds size limit")) {
            _ = try await SyncFolderService.verifySegmentOffMain(
                url: huge, found: group, trust: group.trust, isReadable: { _ in true }
            )
        }
    }

    // MARK: SYN-011

    @Test("compaction with nothing sendable remembers skipped segment count and does not rescan until log grows")
    func whenCompactionHasNothingSendable_thenRepeatedPassesSkipUntilLogGrows() async throws {
        var timing = SyncFolderService.Timing()
        timing.compactAfterSegments = 1
        let a = try pair(timing: timing).a
        try await a.copy("first")
        time.advance()
        await a.service.syncNow()
        try await a.copy("second")
        time.advance()
        await a.service.syncNow()
        // Delete all clips and clear tombstones so markOwnForSnapshot returns 0 while multiple segments exist.
        let context = ModelContext(a.container)
        for item in try context.fetch(FetchDescriptor<ClipboardItem>()) {
            context.delete(item)
        }
        for row in try context.fetch(FetchDescriptor<DeletedItemTombstone>()) {
            context.delete(row)
        }
        try context.save()
        let logDir = layout.log("mac-a")
        let dummy1 = logDir.appendingPathComponent("000000000090-000000000090.pestolog")
        let dummy2 = logDir.appendingPathComponent("000000000091-000000000091.pestolog")
        try Data().write(to: dummy1)
        try Data().write(to: dummy2)
        await a.service.syncNow()
        let skippedAt = a.service.skippedCompactionAtCount
        #expect(skippedAt != nil)
        // A second pass with unchanged segment count leaves skippedCompactionAtCount untouched.
        await a.service.syncNow()
        #expect(a.service.skippedCompactionAtCount == skippedAt)
    }

    // MARK: SYN-012

    @Test("200 clips without blobs do not block a newer clip from syncing")
    func when200BrokenClipsExist_thenNewClipStillSyncs() async throws {
        let sites = try pair()
        let (a, b) = (sites.a, sites.b)
        for idx in 0..<200 {
            try await a.copy("broken-\(idx)")
        }
        let context = ModelContext(a.container)
        for item in try context.fetch(FetchDescriptor<ClipboardItem>()) {
            item.blob = nil
        }
        try context.save()
        try await a.copy("healthy-clip")
        await settle(a, b)
        #expect(try b.texts().contains("healthy-clip"))
    }

    @Test("200 clips awaiting background analysis do not starve a ready clip")
    func when200AnalysisPendingClipsExist_thenReadyClipStillSyncs() async throws {
        let sites = try pair()
        let (a, b) = (sites.a, sites.b)
        for idx in 0..<200 {
            try await a.copy("pending-\(idx)")
        }
        let context = ModelContext(a.container)
        for item in try context.fetch(FetchDescriptor<ClipboardItem>()) {
            item.analysisPending = true
        }
        try context.save()
        try await a.copy("ready-now")
        await settle(a, b)
        #expect(try b.texts() == ["ready-now"])
    }

    // MARK: SYN-013

    @Test("iCloud conflict copy vault file with smaller hash does not lock out a device with the real key")
    func whenConflictCopyVaultFilePresent_thenRealVaultStillOpens() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-syn013-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let vaultLayout = SyncFolderLayout(root: root)
        let identity = SyncIdentity(deviceID: "a", name: "a", keys: .generate())
        let store = ThisDeviceSyncKeyStore(secrets: MemorySecrets())
        let made = try SyncGroupManager.create(layout: vaultLayout, identity: identity, keyStore: store)

        let realHash = try Data(SHA256.hash(data: Data(contentsOf: vaultLayout.vault(epoch: 1)))).hexString
        var planted = false
        for _ in 0..<500 {
            let keys = SyncDeviceKeys.generate()
            let data = try SyncVault.create(
                vaultID: made.group.vault.vaultID, epoch: 1, syncKey: .generate(), creator: keys
            ).serialized(signedBy: keys)
            guard Data(SHA256.hash(data: data)).hexString < realHash else { continue }
            try data.write(to: root.appendingPathComponent("vault-1 2.pestosync"))
            planted = true
            break
        }
        #expect(planted)
        #expect(vaultLayout.vaultFiles().count == 1)
        if case .ready = try SyncGroupManager.open(layout: vaultLayout, keyStore: store) {
            // Expected
        } else {
            Issue.record("Expected real vault to open despite conflict copy")
        }
    }

    // MARK: SYN-014

    @Test("Keychain error during legacy device ID lookup does not persist a random ID")
    func whenKeychainErrorsDuringLegacyLookup_thenDefaultsStaysEmptyAndNextReadRecovers() {
        let defaults = ThrowawayDefaults.make()
        let config = RuntimeConfiguration(mode: .normal, session: "test", seed: .empty, accessibility: .trusted)

        let failed = DeviceIdentity.current(
            configuration: config,
            defaults: defaults,
            legacyLoader: { throw BlobEncryption.Error.keychainAccessFailed(errSecAuthFailed) }
        )
        #expect(failed == DeviceIdentity.unavailableID)
        #expect((defaults.value(for: Setting.deviceID) as String).isEmpty)

        let recovered = DeviceIdentity.current(
            configuration: config,
            defaults: defaults,
            legacyLoader: { "legacy-mac-uuid" }
        )
        #expect(recovered == "legacy-mac-uuid")
        #expect((defaults.value(for: Setting.deviceID) as String) == "legacy-mac-uuid")
    }

    // MARK: SYN-016

    #if os(macOS)
    @Test("replacing a synced picture under a known ID is not dropped when a similar picture exists")
    func whenRemotePictureUpdateMatchesLookalike_thenClipIsPreservedWithNewTitle() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing())
        let png1 = try makeTestPNG(color: .systemBlue, dotColor: .white)
        let png2 = try makeTestPNG(color: .systemBlue, dotColor: .yellow)
        let png3 = try makeTestPNG(color: .systemBlue, dotColor: .red)

        let id1 = UUID()
        let id2 = UUID()
        let s1 = SyncStamp(wallMillis: 1000, counter: 0, deviceID: "mac-b")
        let s3 = SyncStamp(wallMillis: 3000, counter: 0, deviceID: "mac-b")

        let rec1 = try makeImageRecord(id: id1, png: png1, title: "Original", stamp: s1)
        // Insert both distinct clips directly so both exist in the store.
        _ = try await service.applySync([rec1])
        try await service.ingest(
            PasteboardCapture(
                typeIdentifier: "public.png", payload: png2, payloadString: nil,
                frontmostBundleID: nil, timestamp: .now, contentHash: Data(SHA256.hash(data: png2)).hexString,
                isRemote: false, isConcealed: false
            ),
            preferredItemID: id2, popsLookalikePicture: false, checksLookalikePicture: false
        )
        let updated = try makeImageRecord(id: id1, png: png3, title: "Updated Title", stamp: s3)
        let summary = try await service.applySync([updated])
        #expect(summary.updated == 1)
        let items = try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
        let found = items.first { $0.id == id1 }
        #expect(found != nil)
        #expect(found?.customTitle == "Updated Title")
    }

    private func makeTestPNG(color: NSColor, dotColor: NSColor) throws -> Data {
        let image = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            color.setFill()
            rect.fill()
            dotColor.setFill()
            NSRect(x: 2, y: 2, width: 2, height: 2).fill()
            return true
        }
        let tiff = try #require(image.tiffRepresentation)
        let rep = try #require(NSBitmapImageRep(data: tiff))
        return try #require(rep.representation(using: .png, properties: [:]))
    }

    private func makeImageRecord(id: UUID, png: Data, title: String, stamp: SyncStamp) throws -> SyncRecord {
        var meta = SyncItemRecord(
            id: id,
            plainHash: Data(SHA256.hash(data: png)).hexString,
            mimeType: "public.png",
            timestamp: Date(timeIntervalSince1970: Double(stamp.wallMillis) / 1000)
        )
        meta.curation.customTitle = title
        return try SyncRecord(
            kind: .item, sequence: 1, stamp: stamp, metadata: SyncRecord.encode(meta), payload: png
        )
    }
    #endif

    // MARK: SYN-017

    @Test("held count includes kept concealed copies filed under non-credential categories when secrets sync is on")
    func whenKeptConcealedCopyHasAPIKeyCategory_thenStaysHereCountIncludesIt() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container, environment: .testing())
        let apiKey = "sk-proj-1234567890abcdefghijklmnopqrstuvwxyz1234567890"
        try await service.ingest(PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text",
            payload: Data(apiKey.utf8),
            payloadString: apiKey,
            frontmostBundleID: "com.1password.1password",
            timestamp: .now,
            contentHash: Data(SHA256.hash(data: Data(apiKey.utf8))).hexString,
            isRemote: false,
            isConcealed: true
        ))
        let context = ModelContext(container)
        let items = try context.fetch(FetchDescriptor<ClipboardItem>())
        let item = try #require(items.first)
        #expect(item.isKeptConcealedCopy)
        #expect(SyncEligibility.staysHereCount(in: context, includeSensitive: true) == 1)
        #expect(SyncEligibility.staysHereCount(in: context, includeSensitive: false) == 1)
    }

    // MARK: SEC-023

    @Test("pinned peer post-quantum keys cannot be replaced within an epoch, while nil to PQ upgrade is allowed")
    func whenPeerPQKeysReplacedWithinEpoch_thenHighWaterAndTrustKeepPinnedKeys() {
        let oldKeys = SyncDevicePublicKeys(
            signing: Data(repeating: 1, count: 32),
            agreement: Data(repeating: 2, count: 32),
            pqSigning: Data(repeating: 3, count: 16),
            pqAgreement: Data(repeating: 4, count: 16)
        )
        var replaced = oldKeys
        replaced.pqSigning = Data(repeating: 9, count: 16)
        replaced.pqAgreement = Data(repeating: 8, count: 16)

        var water = SyncHighWater()
        water.pin("mac-b", .init(name: "B", firstSeen: time.now, keys: oldKeys))
        water.pin("mac-b", .init(name: "B", firstSeen: time.now, keys: replaced))
        #expect(water.pins?["mac-b"]?.keys == oldKeys)

        let syncKey = SyncKey.generate()
        let creator = SyncDeviceKeys.generate()
        let vault = SyncVault.create(epoch: 1, syncKey: syncKey, creator: creator)
        let tamperedRecord = SyncDeviceRecord(
            deviceID: "mac-b",
            name: "B",
            keys: replaced,
            epoch: 1,
            createdAt: time.now
        )
        let group = SyncGroup(vault: vault, key: syncKey, devices: [tamperedRecord])
        let trust = group.trust(pinnedKeys: ["mac-b": oldKeys])
        #expect(trust.signers[oldKeys.keyID] == oldKeys)

        // Classical-only -> PQ upgrade remains permitted.
        let classicalOnly = SyncDevicePublicKeys(signing: oldKeys.signing, agreement: oldKeys.agreement)
        var upgradeWater = SyncHighWater()
        upgradeWater.pin("mac-c", .init(name: "C", firstSeen: time.now, keys: classicalOnly))
        upgradeWater.pin("mac-c", .init(name: "C", firstSeen: time.now, keys: oldKeys))
        #expect(upgradeWater.pins?["mac-c"]?.keys == oldKeys)
    }

    // MARK: PLT-007

    #if os(macOS)
    @Test("SyncFolderWatcher releases its callback box cleanly on rapid start/stop under concurrent writes")
    func whenWatcherStopsRapidlyUnderWrites_thenCallbackBoxReleasesCleanly() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-plt007-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let writerTask = Task.detached {
            for idx in 0..<200 {
                if Task.isCancelled { break }
                try? Data("w\(idx)".utf8).write(to: dir.appendingPathComponent("f\(idx % 10).txt"))
            }
        }
        for _ in 0..<50 {
            let watcher = SyncFolderWatcher(url: dir, latency: 0.01) {}
            watcher.start()
            #expect(watcher.hasActiveCallbackBox)
            watcher.stop()
            #expect(!watcher.isWatching)
        }
        writerTask.cancel()
        await writerTask.value

        let finalWatcher = SyncFolderWatcher(url: dir, latency: 0.01) {}
        finalWatcher.start()
        #expect(finalWatcher.hasActiveCallbackBox)
        finalWatcher.stop()
        // Wait briefly for the dispatch queue to drain any pending FSEvents teardown release.
        for _ in 0..<20 where finalWatcher.hasActiveCallbackBox {
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(!finalWatcher.hasActiveCallbackBox)
    }
    #endif
}
