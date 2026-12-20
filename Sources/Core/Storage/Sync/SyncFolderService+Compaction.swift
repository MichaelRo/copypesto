// SPDX-License-Identifier: MIT
import Foundation

extension SyncFolderService {
    /// A long log is replaced by a snapshot: this Mac sends again, with their own stamps, everything it last changed
    /// (a record applied twice changes nothing), then removes the segments before it. A Mac that is still behind jumps
    /// to the snapshot (`SyncHighWater`), one that joins reads from it, and the files of clips that are gone with it.
    func compactIfNeeded(_ found: SyncGroup) async throws {
        let names = ownSegmentNames()
        guard names.count > max(timing.compactAfterSegments, 2 * segmentsAfterCompaction) else { return }
        try await replaceLogWithSnapshot(found, existingNames: names)
    }

    /// Detects a locally poisoned far-ahead `SyncClock` (e.g., system clock jumped years ahead briefly and returned),
    /// confirms peers do not agree with the far-future time, resets the clock, restamps poisoned local rows, and
    /// replaces this device's log with a clean snapshot so peers can resume applying it.
    func repairFarAheadClockIfNeeded(_ found: SyncGroup) async throws {
        let currentNow = now()
        guard let clock = SyncJournal.clock(for: container), clock.isFarAhead(of: currentNow) else { return }
        let peerAheadDates = water.marks.values.compactMap(\.lastChange) + found.devices.map(\.createdAt)
        let peersFarAhead = peerAheadDates.contains {
            $0.timeIntervalSince(currentNow) > SyncStamp.farAheadLimit
        }
        guard !peersFarAhead else { return }
        clock.resetToNow(at: currentNow)
        let repaired = try await storage.repairFarAheadStamps(deviceID: identity.deviceID, now: currentNow)
        let existingNames = ownSegmentNames()
        guard repaired > 0 || !existingNames.isEmpty else { return }
        try await replaceLogWithSnapshot(found, existingNames: existingNames)
    }

    private func replaceLogWithSnapshot(_ found: SyncGroup, existingNames: [String]) async throws {
        let snapshotStart = ownLast.sequence + 1
        guard try await storage.markOwnForSnapshot(deviceID: identity.deviceID, now: now()) > 0 else { return }
        try await write(found, snapshot: true)
        guard ownLast.sequence >= snapshotStart else { return }
        for name in existingNames {
            guard let last = Self.sequenceRange(of: name)?.last, last < snapshotStart else { continue }
            try? FileManager.default.removeItem(at: layout.log(identity.deviceID).appendingPathComponent(name))
        }
        removeUnreferencedBlobs(found)
        segmentsAfterCompaction = ownSegmentNames().count
    }

    private func ownSegmentNames() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: layout.log(identity.deviceID).path)) ?? [])
            .filter { $0.hasSuffix(".pestolog") }.sorted()
    }

    private func removeUnreferencedBlobs(_ found: SyncGroup) {
        var referenced: Set<String> = []
        let trust = found.trust(pinnedKeys: (water.pins ?? [:]).compactMapValues(\.keys))
        for name in ownSegmentNames() {
            let url = layout.log(identity.deviceID).appendingPathComponent(name)
            guard let data = SyncFolderService.readBoundedRegularFile(at: url),
                  let verified = try? SyncSegmentReader.verify(
                      data, syncKey: found.key, trust: trust, vaultID: found.vault.vaultID, epoch: found.epoch
                  ), let records = try? verified.records() else { return }
            for record in records where record.kind == .item {
                if let blob = try? record.decodeMetadata(SyncItemRecord.self).blobName {
                    referenced.insert(SyncBlobFile.fileName(blob))
                }
            }
        }
        let folder = layout.blobs(identity.deviceID)
        for file in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            where file.hasSuffix(".pestoblob") && !referenced.contains(file)
        {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
    }

    func recoverOwnLogIfNeeded(_ found: SyncGroup) async throws -> Bool {
        guard !ownLogRecovered else { return true }
        guard let recovered = try await Self.recoverOwnLogOffMain(
            layout: layout,
            deviceID: identity.deviceID,
            found: found,
            knownEnd: water.ownLogEnd,
            isReadable: isReadable
        ) else { return false }
        if let last = recovered {
            ownLast = last
            water.recordOwnLogEnd(epoch: found.epoch, sequence: last.sequence, manifestHash: last.hash)
            saveWater()
        }
        ownLogRecovered = true
        return true
    }

    func ensureWaterLoaded() -> Bool {
        guard waterUnavailable else { return true }
        switch highWaterStore.loadChecked() {
        case let .loaded(loaded):
            water = loaded
            savedWater = loaded
            waterUnavailable = false
            return true
        case .unavailable:
            onDevicesChange?([])
            set(.waitingForFolder)
            return false
        }
    }

    func resealWater(_ replacement: SyncHighWater? = nil) {
        if let replacement {
            water = replacement
            waterUnavailable = false
        }
        guard !waterUnavailable else { return }
        highWaterStore.save(water)
        savedWater = water
    }

    func reloadGroupOffMain(preferring joined: Data) async throws -> SyncGroup? {
        if case let .ready(reloaded) = try await Self.openGroupOffMain(
            layout: layout, keyStore: keyStore, preferring: joined
        ) {
            return reloaded
        }
        return nil
    }
}
