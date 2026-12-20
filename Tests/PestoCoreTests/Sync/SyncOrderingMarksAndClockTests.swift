// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Sync segment ordering, marks durability, and clock recovery")
@MainActor
struct SyncOrderingMarksAndClockTests {
    let layout = SyncFolderLayout(
        root: FileManager.default.temporaryDirectory.appendingPathComponent("pesto-pr3-\(UUID().uuidString)")
    )
    let time = TimeBox()

    private func pair(
        timeA: TimeBox? = nil,
        timing: SyncFolderService.Timing? = nil
    ) throws
    -> (a: SyncSite, b: SyncSite) {
        let a = try SyncSite(name: "mac-a", layout: layout, time: timeA ?? time, timing: timing)
        let b = try SyncSite(name: "mac-b", layout: layout, time: time)
        let made = try SyncGroupManager.create(
            layout: layout, identity: a.identity, keyStore: a.keyStore, now: time.now
        )
        try b.keyStore.saveSyncKey(made.group.key, vaultID: made.group.vault.vaultID, epoch: 1)
        return (a, b)
    }

    private func settle(_ sites: SyncSite...) async {
        for _ in 0..<2 {
            for site in sites {
                time.advance()
                await site.service.syncNow()
            }
        }
    }

    private func segments(_ name: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: layout.log(name).path)
            .filter { $0.hasSuffix(".pestolog") }.sorted()
    }

    private func relaunch(_ site: SyncSite, water: any SyncHighWaterStoring) -> SyncFolderService {
        let time = time
        return SyncFolderService(
            container: site.container, storage: site.storage, layout: layout, identity: site.identity,
            keyStore: site.keyStore, highWater: water, timing: .init(), includeSensitive: { false },
            isLocked: { false }, now: { time.now }
        )
    }

    // MARK: SYN-003

    @Test("segments that arrive after a later one are still read on first contact")
    func whenLaterSegmentArrivesFirstOnFirstContact_thenEarlierSegmentsAreStillApplied() async throws {
        let (a, b) = try pair()
        for text in ["one", "two", "three"] {
            try await a.copy(text)
            time.advance()
            await a.service.syncNow()
        }
        let names = try segments("mac-a")
        #expect(names.count >= 3)
        let aside = layout.root.deletingLastPathComponent().appendingPathComponent("aside-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: aside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: aside) }
        for name in names.dropLast() {
            try FileManager.default.moveItem(
                at: layout.log("mac-a").appendingPathComponent(name),
                to: aside.appendingPathComponent(name)
            )
        }

        await settle(b)
        for name in names.dropLast() {
            try FileManager.default.moveItem(
                at: aside.appendingPathComponent(name),
                to: layout.log("mac-a").appendingPathComponent(name)
            )
        }
        await settle(b)

        #expect(try b.texts() == ["one", "three", "two"], "status \(b.service.status)")
    }

    @Test("SyncHighWater tracks holes when a later snapshot segment arrives first and fills them later")
    func whenLaterSnapshotSegmentArrivesBeforeEarlierSnapshotSegment_thenHoleFillsWithoutMovingMarkBack() throws {
        var water = SyncHighWater()
        let secondSnapshot = SyncManifest(
            vaultID: "v1", deviceID: "mac-a", epoch: 1, firstSequence: 501, lastSequence: 700,
            recordCount: 200, bodyDigest: "d2", previousManifestHash: "prev-500", createdAt: .now,
            signerKeyID: "k1", snapshot: true
        )
        let firstSnapshot = SyncManifest(
            vaultID: "v1", deviceID: "mac-a", epoch: 1, firstSequence: 101, lastSequence: 500,
            recordCount: 400, bodyDigest: "d1", previousManifestHash: "prev-100", createdAt: .now,
            signerKeyID: "k1", snapshot: true
        )
        #expect(try water.decide(secondSnapshot, currentEpoch: 1) == .apply)
        try water.record(secondSnapshot)
        let hashAfterSecond = try secondSnapshot.hash()
        #expect(water.mark(for: "mac-a")?.sequence == 700)
        #expect(water.mark(for: "mac-a")?.holes == [.init(first: 1, last: 500)])

        #expect(try water.decide(firstSnapshot, currentEpoch: 1) == .apply)
        try water.record(firstSnapshot)
        #expect(water.mark(for: "mac-a")?.sequence == 700)
        #expect(water.mark(for: "mac-a")?.manifestHash == hashAfterSecond)
        #expect(water.mark(for: "mac-a")?.holes == [.init(first: 1, last: 100)])
        #expect(try water.decide(firstSnapshot, currentEpoch: 1) == .duplicate)
    }

    // MARK: SYN-009

    @Test("a relaunch that sees an empty log folder waits instead of restarting sequence numbers")
    func whenRelaunchSeesEmptyLogFolder_thenItWaitsAndPreservesSequenceNumbers() async throws {
        let (a, b) = try pair()
        for text in ["one", "two"] {
            try await a.copy(text)
            time.advance()
            await a.service.syncNow()
        }
        await settle(b)
        #expect(try b.texts() == ["one", "two"])

        let log = layout.log("mac-a")
        let aside = layout.root.deletingLastPathComponent().appendingPathComponent("a-\(UUID().uuidString)")
        try FileManager.default.moveItem(at: log, to: aside)
        try FileManager.default.createDirectory(at: log, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: aside) }

        let again = relaunch(a, water: a.highWater)
        try await a.copy("three")
        time.advance()
        await again.syncNow()
        #expect(again.status == .waitingForFolder)
        #expect(try segments("mac-a").isEmpty)

        for name in try FileManager.default.contentsOfDirectory(atPath: aside.path) {
            try FileManager.default.moveItem(
                at: aside.appendingPathComponent(name),
                to: log.appendingPathComponent(name)
            )
        }
        time.advance()
        await again.syncNow()
        await settle(b)

        #expect(try b.texts() == ["one", "three", "two"], "B status \(b.service.status)")
    }

    @Test("an unparseable foreign .pestolog filename does not reset sequence numbering")
    func whenForeignPestologFilenameExists_thenRecoveryIgnoresIt() async throws {
        let (a, b) = try pair()
        try await a.copy("first")
        await settle(a, b)
        try Data("garbage".utf8).write(to: layout.log("mac-a").appendingPathComponent("z.pestolog"))

        let again = relaunch(a, water: a.highWater)
        try await a.copy("second")
        time.advance()
        await again.syncNow()
        await settle(b)

        #expect(try b.texts() == ["first", "second"])
    }

    // MARK: SYN-005 & SYN-015

    @Test("SealedFile keeps the file intact when it cannot be read due to permissions, and marks stay unavailable")
    func whenSealedFileCannotBeRead_thenFileIsNotDeletedAndHighWaterWaits() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-sealed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("sync-highwater.sealed")
        let store = SealedHighWaterStore(url: url)

        var water = SyncHighWater()
        try water.admit(vaultID: Data([1, 2, 3, 4]), epoch: 1)
        store.save(water)
        #expect(FileManager.default.fileExists(atPath: url.path))

        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path) }

        #expect(store.loadChecked() == .unavailable)
        #expect(FileManager.default.fileExists(atPath: url.path), "unreadable marks file must not be deleted")

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        #expect(store.loadChecked() == .loaded(water))
    }

    @Test("carrying sync marks across Clear Everything key rotation keeps other devices' cleared clips from returning")
    func whenClearEverythingRotatesKey_thenResealedMarksPreventReplay() async throws {
        let (a, b) = try pair()
        try await b.copy("from b")
        await settle(b, a)
        #expect(try a.texts() == ["from b"])

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-rot-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("sync-highwater.sealed")

        let store = SealedHighWaterStore(url: fileURL)
        let snapshot = a.highWater.load()
        store.save(snapshot)
        try await a.storage.clearEverything()
        #expect(try a.texts().isEmpty)

        // Simulate a rotated install key by sealing the file under an unrelated key: loadChecked reports unavailable
        // without deleting the file, and resealing the snapshotted marks restores rollback protection cleanly.
        let otherKey = SymmetricKey(size: .bits256)
        let box = try AES.GCM.seal(
            JSONEncoder().encode(snapshot),
            using: otherKey,
            authenticating: Data("pesto.sealed-file:\(fileURL.lastPathComponent)".utf8)
        )
        let foreignPayload = try JSONSerialization.data(withJSONObject: [
            "nonce": Data(box.nonce).base64EncodedString(),
            "ciphertext": (Data(box.ciphertext) + Data(box.tag)).base64EncodedString()
        ])
        try foreignPayload.write(to: fileURL)
        #expect(store.loadChecked() == .unavailable)
        #expect(FileManager.default.fileExists(atPath: fileURL.path))

        store.save(snapshot)
        #expect(store.loadChecked() == .loaded(snapshot))

        let relaunched = relaunch(a, water: store)
        time.advance()
        await relaunched.syncNow()

        #expect(try a.texts().isEmpty)
        #expect(store.load().vaultFloor == snapshot.vaultFloor)
    }

    // MARK: SYN-008

    @Test("a device whose clock was once far ahead recovers once its clock is corrected")
    func whenClockWasFarAheadAndReturnsToNormal_thenDeviceRecoversAndPeersReceiveClips() async throws {
        let timeA = TimeBox()
        let (a, b) = try pair(timeA: timeA)
        let fourYears: TimeInterval = 126_144_000

        timeA.advance(by: fourYears)
        try await a.copy("while wrong")
        timeA.advance(by: -fourYears)
        timeA.advance()
        try await a.copy("after the fix")

        await settle(a, b)

        #expect(try b.texts().contains("after the fix"), "B status \(b.service.status)")
        #expect(try b.texts().contains("while wrong"), "B status \(b.service.status)")
        if case .upToDate = b.service.status {} else { Issue.record("expected B upToDate, got \(b.service.status)") }
    }
}
