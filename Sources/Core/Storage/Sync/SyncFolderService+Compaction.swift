// SPDX-License-Identifier: MIT
import Foundation

extension SyncFolderService {
    /// A long log is replaced by a snapshot: this Mac sends again, with their own stamps, everything it last changed
    /// (a record applied twice changes nothing), then removes the segments before it. A Mac that is still behind jumps
    /// to the snapshot (`SyncHighWater`), one that joins reads from it, and the files of clips that are gone with it.
    func compactIfNeeded(_ found: SyncGroup) async throws {
        let names = ownSegmentNames()
        if let skipped = skippedCompactionAtCount, names.count <= skipped { return }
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
        guard try await storage.markOwnForSnapshot(deviceID: identity.deviceID, now: now()) > 0 else {
            skippedCompactionAtCount = existingNames.count
            return
        }
        try await write(found, snapshot: true)
        guard ownLast.sequence >= snapshotStart else {
            skippedCompactionAtCount = ownSegmentNames().count
            return
        }
        let trust = found.trust(pinnedKeys: pinnedKeys)
        guard let verified = await Self.verifySnapshotSegmentsOffMain(
            logDirectory: layout.log(identity.deviceID),
            fromSequence: snapshotStart,
            found: found,
            trust: trust
        ) else {
            skippedCompactionAtCount = ownSegmentNames().count
            return
        }
        for name in existingNames {
            guard let last = Self.sequenceRange(of: name)?.last, last < snapshotStart else { continue }
            try? FileManager.default.removeItem(at: layout.log(identity.deviceID).appendingPathComponent(name))
        }
        await Self.removeUnreferencedBlobsOffMain(
            layout: layout,
            deviceID: identity.deviceID,
            found: found,
            trust: trust,
            alreadyVerified: verified.verifiedNames,
            alreadyReferenced: verified.referencedBlobs
        )
        skippedCompactionAtCount = nil
        segmentsAfterCompaction = ownSegmentNames().count
    }

    private func ownSegmentNames() -> [String] {
        Self.segmentNames(in: layout.log(identity.deviceID))
    }

    func recoverOwnLogIfNeeded(_ found: SyncGroup) async throws -> Bool {
        guard !ownLogRecovered else { return true }
        switch try await Self.recoverOwnLogOffMain(
            layout: layout,
            deviceID: identity.deviceID,
            found: found,
            knownEnd: water.ownLogEnd,
            isReadable: isReadable
        ) {
        case .notHere: return false
        case .empty: break
        case let .end(sequence, hash):
            ownLast = (sequence, hash)
            water.recordOwnLogEnd(epoch: found.epoch, sequence: sequence, manifestHash: hash)
            saveWater()
        }
        ownLogRecovered = true
        return true
    }

    func ensureWaterLoaded() -> Bool {
        guard waterLoadFailure != nil else { return true }
        switch highWaterStore.loadChecked() {
        case let .loaded(loaded):
            water = loaded
            savedWater = loaded
            waterLoadFailure = nil
            return true
        case .unavailable:
            waterLoadFailure = .unavailable
            onDevicesChange?([])
            set(.waitingForFolder)
            return false
        case .corrupt:
            waterLoadFailure = .corrupt
            onDevicesChange?([])
            set(.refused(SyncCopy.corruptSyncState(deviceKind)))
            return false
        }
    }

    func resealWater(_ replacement: SyncHighWater? = nil) {
        if let replacement {
            water = replacement
            waterLoadFailure = nil
        }
        guard waterLoadFailure == nil else { return }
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

    struct PeerBatch {
        var records: [SyncRecord] = []
        var blobs: [String: Data] = [:]
        var hasManifests = false
        var blobBytes = 0

        var needsFlush: Bool {
            records.count >= 500 || blobBytes >= 32 * 1024 * 1024
        }

        mutating func append(records newRecords: [SyncRecord], blobs newBlobs: [String: Data]) {
            records.append(contentsOf: newRecords)
            for (key, data) in newBlobs {
                blobs[key] = data
                blobBytes += data.count
            }
            hasManifests = true
        }

        mutating func reset() {
            records.removeAll(keepingCapacity: true)
            blobs.removeAll(keepingCapacity: true)
            hasManifests = false
            blobBytes = 0
        }
    }

    func flushPeerBatch(
        _ batch: inout PeerBatch, device: String, pendingWater: SyncHighWater
    ) async throws
    -> Int {
        guard !batch.records.isEmpty || batch.hasManifests else { return 0 }
        let coalesced = SyncRecordCoalescer.coalesce(batch.records)
        let blobs = batch.blobs
        let summary = try await storage.applySync(coalesced, blob: { blobs[$0] })
        if summary.clockRefused > 0 { throw SyncError.clockFarAhead }
        guard !isStopped else { return summary.added + summary.updated + summary.removed }
        water.adoptMark(of: device, from: pendingWater)
        saveWater()
        batch.reset()
        return summary.added + summary.updated + summary.removed
    }

    struct PeerReadContext {
        let device: String
        let todo: [String]
        let found: SyncGroup
        let trust: SyncTrust
    }

    enum SegmentStep {
        case segment(index: Int, VerifiedSyncSegment)
        case skip
        case wait
    }

    /// Reads and authenticates `context.todo[index]`, skipping older-epoch files and (before any current-epoch
    /// segment is applied) skipping evicted pre-epoch placeholders when a later current-epoch start segment is ready.
    func nextVerifiedSegment(
        at index: Int, context: PeerReadContext, water: inout SyncHighWater
    ) async throws
    -> SegmentStep {
        let name = context.todo[index]
        let url = layout.log(context.device).appendingPathComponent(name)
        let read = try await Self.verifySegmentOffMain(
            url: url, found: context.found, trust: context.trust, isReadable: isReadable
        )
        switch read {
        case let .verified(verified):
            return .segment(index: index, verified)
        case .otherEpoch:
            if let last = Self.sequenceRange(of: name)?.last {
                water.recordSkippedEpoch(deviceID: context.device, epoch: context.found.epoch, throughSequence: last)
            }
            return .skip
        case .notHere:
            if let epochStart = try await findEpochStartAfterPlaceholder(
                context: context, from: index + 1, water: water
            ) {
                return .segment(index: epochStart.index, epochStart.segment)
            }
            return .wait
        }
    }

    /// Before any current-epoch segment has been applied for `device`, an unreadable segment may be an iCloud-evicted
    /// file from an older epoch. If a later readable, authenticated segment for `device` in `found.epoch` starts the
    /// epoch (`previousManifestHash == zeroHash`), we can safely skip the pre-epoch placeholder(s).
    func findEpochStartAfterPlaceholder(
        context: PeerReadContext,
        from startIndex: Int,
        water: SyncHighWater
    ) async throws
    -> (index: Int, segment: VerifiedSyncSegment)? {
        if let currentMark = water.mark(for: context.device),
           currentMark.epoch == context.found.epoch,
           currentMark.manifestHash != SyncManifest.zeroHash
        {
            return nil
        }
        guard startIndex < context.todo.count else { return nil }
        for probe in startIndex..<context.todo.count {
            try Task.checkCancellation()
            let url = layout.log(context.device).appendingPathComponent(context.todo[probe])
            guard case let .verified(segment) = try await Self.verifySegmentOffMain(
                url: url, found: context.found, trust: context.trust, isReadable: isReadable
            ) else { continue }
            guard segment.manifest.deviceID == context.device else { throw SyncError.badSignature }
            if segment.manifest.previousManifestHash == SyncManifest.zeroHash {
                return (probe, segment)
            }
            return nil
        }
        return nil
    }
}
