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
        guard !isStopped else { return }
        try Task.checkCancellation()
        for name in existingNames {
            guard let last = Self.sequenceRange(of: name)?.last, last < snapshotStart else { continue }
            try? FileManager.default.removeItem(at: layout.log(identity.deviceID).appendingPathComponent(name))
        }
        guard !isStopped else { return }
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
            water: water,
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

    struct SkippedSegmentKey: Hashable {
        let deviceID: String
        let epoch: UInt32
        let name: String
        let size: Int64
        let modifiedAt: TimeInterval
    }

    func flushPeerBatch(
        _ batch: inout PeerBatch, device: String, pendingWater: SyncHighWater
    ) async throws
    -> Int {
        guard !batch.records.isEmpty || batch.hasManifests else { return 0 }
        let coalesced = SyncRecordCoalescer.coalesce(batch.records)
        var appliedCount = 0
        if !coalesced.isEmpty {
            let blobs = batch.blobs
            let tally = SyncRemovalTally()
            let outcome: Result<SyncApplySummary, any Error>
            do {
                outcome = try await .success(storage.applySync(coalesced, blob: { blobs[$0] }, removals: tally))
            } catch {
                outcome = .failure(error)
            }
            await report(tally)
            let summary = try outcome.get()
            if summary.clockRefused > 0 { throw SyncError.clockFarAhead }
            appliedCount = summary.added + summary.updated + summary.removed
        }
        guard !isStopped else { return appliedCount }
        water.adoptMark(of: device, from: pendingWater)
        saveWater()
        batch.reset()
        return appliedCount
    }

    private func report(_ tally: SyncRemovalTally) async {
        guard tally.total > 0, let remaining = try? await storage.clipCount() else { return }
        onClipsRemoved?(SyncRemoval(clips: tally.total, remaining: remaining))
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

    private func skippedKey(device: String, epoch: UInt32, name: String, url: URL) -> SkippedSegmentKey? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
              let size = values.fileSize,
              let modified = values.contentModificationDate else { return nil }
        return SkippedSegmentKey(
            deviceID: device, epoch: epoch, name: name, size: Int64(size), modifiedAt: modified.timeIntervalSince1970
        )
    }

    private func rememberSkippedOldEpoch(_ key: SkippedSegmentKey?) {
        guard let key else { return }
        if skippedOldEpochSegments.count >= 2048 { skippedOldEpochSegments.removeAll() }
        skippedOldEpochSegments.insert(key)
    }

    /// Reads and authenticates `context.todo[index]`, skipping older-epoch files (cached in memory only, never
    /// advancing persisted high-water marks) and, before any current-epoch segment is applied, skipping evicted
    /// pre-epoch placeholders when a later current-epoch start segment is ready locally.
    func nextVerifiedSegment(
        at index: Int, context: PeerReadContext, water: SyncHighWater
    ) async throws
    -> SegmentStep {
        let name = context.todo[index]
        let url = layout.log(context.device).appendingPathComponent(name)
        let cacheKey = skippedKey(
            device: context.device, epoch: context.found.epoch, name: name, url: url
        )
        if let cacheKey, skippedOldEpochSegments.contains(cacheKey) { return .skip }
        let read = try await Self.verifySegmentOffMain(
            url: url, found: context.found, trust: context.trust, isReadable: isReadable
        )
        switch read {
        case let .verified(verified):
            return .segment(index: index, verified)
        case .olderEpoch:
            rememberSkippedOldEpoch(cacheKey)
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
    /// file from an older epoch. Probes locally present later segments (without triggering iCloud downloads) and skips
    /// the pre-epoch placeholder(s) only when an authenticated `found.epoch` start segment (`previousManifestHash ==
    /// zeroHash`) is already ready.
    func findEpochStartAfterPlaceholder(
        context: PeerReadContext,
        from startIndex: Int,
        water: SyncHighWater
    ) async throws
    -> (index: Int, segment: VerifiedSyncSegment)? {
        if water.mark(for: context.device)?.epoch == context.found.epoch { return nil }
        guard startIndex < context.todo.count else { return nil }
        let probeLimit = min(context.todo.count, startIndex + 256)
        for probe in startIndex..<probeLimit {
            try Task.checkCancellation()
            let name = context.todo[probe]
            let url = layout.log(context.device).appendingPathComponent(name)
            let cacheKey = skippedKey(device: context.device, epoch: context.found.epoch, name: name, url: url)
            if let cacheKey, skippedOldEpochSegments.contains(cacheKey) { continue }
            switch try await Self.verifySegmentOffMain(
                url: url, found: context.found, trust: context.trust, isReadable: isLocallyReadable
            ) {
            case .notHere:
                continue
            case .olderEpoch:
                rememberSkippedOldEpoch(cacheKey)
                continue
            case let .verified(segment):
                guard segment.manifest.deviceID == context.device else { throw SyncError.badSignature }
                if segment.manifest.previousManifestHash == SyncManifest.zeroHash {
                    return (probe, segment)
                }
                return nil
            }
        }
        return nil
    }
}
