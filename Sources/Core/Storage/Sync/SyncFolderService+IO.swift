// SPDX-License-Identifier: MIT
import Darwin
import Foundation

extension SyncFolderService {
    private struct SegmentFile {
        let name: String
        let first: UInt64
        let last: UInt64
    }

    enum SegmentRead {
        /// Still a placeholder in iCloud: wait for it.
        case notHere
        /// Header carries an epoch hint strictly older than the current epoch.
        case olderEpoch
        case verified(VerifiedSyncSegment)
    }

    enum OwnLogRead {
        case notHere
        case empty
        case end(sequence: UInt64, hash: String)
    }

    struct WriteContext {
        let found: SyncGroup
        let layout: SyncFolderLayout
        let identity: SyncIdentity
        let folderProbe: FolderProbe
        let now: @Sendable () -> Date
        #if !os(macOS)
        let filePresenter: SyncFolderWatcher?
        #endif
    }

    @concurrent
    static func rootExists(at path: String) async -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    @concurrent
    static func openGroupOffMain(
        layout: SyncFolderLayout, keyStore: any SyncKeyStoring, preferring joined: Data?
    ) async throws
    -> SyncGroupOpening {
        try SyncGroupManager.open(layout: layout, keyStore: keyStore, preferring: joined)
    }

    private enum OwnCandidateCheck {
        case verified(sequence: UInt64, hash: String)
        case unreadable
        case olderEpoch(last: UInt64)
        case ignore
    }

    private nonisolated static func checkOwnSegmentCandidate(
        _ candidate: SegmentFile,
        in logDir: URL,
        deviceID: String,
        found: SyncGroup,
        isReadable: @Sendable (URL) -> Bool
    ) throws
    -> OwnCandidateCheck {
        let url = logDir.appendingPathComponent(candidate.name)
        guard isReadable(url) else { return .unreadable }
        let data: Data
        switch readBoundedRegularFileChecked(at: url, maxBytes: maxSyncFileBytes) {
        case let .data(bytes): data = bytes
        case .unavailable: return .unreadable
        case .tooLarge: throw SyncError.malformed("segment exceeds size limit")
        }
        do {
            let verified = try SyncSegmentReader.verify(
                data, syncKey: found.key, trust: found.trust, vaultID: found.vault.vaultID, epoch: found.epoch
            )
            guard verified.manifest.deviceID == deviceID,
                  verified.manifest.firstSequence == candidate.first,
                  verified.manifest.lastSequence == candidate.last else { return .ignore }
            return try .verified(sequence: verified.manifest.lastSequence, hash: verified.manifest.hash())
        } catch SyncError.wrongEpoch {
            guard let hint = SyncSegmentReader.epochHint(of: data), hint < found.epoch else {
                throw SyncError.wrongEpoch
            }
            return .olderEpoch(last: candidate.last)
        }
    }

    private nonisolated static func readOwnHeadSequence(
        layout: SyncFolderLayout, deviceID: String, found: SyncGroup, isReadable: @Sendable (URL) -> Bool
    )
    -> UInt64 {
        let headURL = layout.head(deviceID)
        guard FileManager.default.fileExists(atPath: headURL.path), isReadable(headURL),
              let headData = SyncSmallFile.read(headURL),
              let head = try? SyncHead.open(
                  headData, syncKey: found.key, trust: found.trust, deviceID: deviceID, epoch: found.epoch
              ) else { return 0 }
        return head.lastSequence
    }

    @concurrent
    static func recoverOwnLogOffMain(
        layout: SyncFolderLayout,
        deviceID: String,
        found: SyncGroup,
        water: SyncHighWater,
        isReadable: @Sendable (URL) -> Bool
    ) async throws
    -> OwnLogRead {
        let logDir = layout.log(deviceID)
        let rawNames = FileManager.default.fileExists(atPath: logDir.path)
            ? try FileManager.default.contentsOfDirectory(atPath: logDir.path)
            : []
        let parsed = rawNames
            .filter { $0.hasSuffix(".pestolog") }
            .compactMap { name -> SegmentFile? in
                guard let range = sequenceRange(of: name), range.first > 0, range.first <= range.last else {
                    return nil
                }
                return SegmentFile(name: name, first: range.first, last: range.last)
            }
            .sorted { ($0.first, $0.last, $0.name) < ($1.first, $1.last, $1.name) }

        let knownEnd = water.ownLogEnd
        let knownEpochSeq: UInt64 = (knownEnd?.epoch == found.epoch && knownEnd?.manifestHash != SyncManifest.zeroHash)
            ? (knownEnd?.sequence ?? 0) : 0
        let expectedEpochSequence = max(
            knownEpochSeq, readOwnHeadSequence(layout: layout, deviceID: deviceID, found: found, isReadable: isReadable)
        )
        let persistedFloor = max(
            water.ownSequenceFloor ?? 0, knownEnd?.epoch == found.epoch ? (knownEnd?.sequence ?? 0) : 0
        )

        var sawUnreadableAtOrAboveExpected = false
        var safeOlderEpochMax: UInt64 = 0
        for candidate in parsed.reversed() {
            switch try checkOwnSegmentCandidate(
                candidate, in: logDir, deviceID: deviceID, found: found, isReadable: isReadable
            ) {
            case let .verified(sequence, hash):
                return sequence < expectedEpochSequence ? .notHere : .end(sequence: sequence, hash: hash)
            case .unreadable:
                if candidate.last >= expectedEpochSequence { sawUnreadableAtOrAboveExpected = true }
            case let .olderEpoch(last):
                if last < UInt64.max / 2 { safeOlderEpochMax = max(safeOlderEpochMax, last) }
            case .ignore:
                continue
            }
        }
        if expectedEpochSequence > 0 { return .notHere }
        if persistedFloor > 0 { return .end(sequence: persistedFloor, hash: SyncManifest.zeroHash) }
        if sawUnreadableAtOrAboveExpected { return .notHere }
        return safeOlderEpochMax > 0 ? .end(sequence: safeOlderEpochMax, hash: SyncManifest.zeroHash) : .empty
    }

    @concurrent
    static func writeSegmentOffMain(
        outbox: SyncOutbox,
        context: WriteContext,
        ownLast: (sequence: UInt64, hash: String),
        snapshot: Bool
    ) async throws
    -> (sequence: UInt64, hash: String) {
        #if os(macOS)
        try writeSegmentBody(outbox: outbox, context: context, ownLast: ownLast, snapshot: snapshot)
        #else
        try await runCoordinated {
            try writeSegmentBody(outbox: outbox, context: context, ownLast: ownLast, snapshot: snapshot)
        }
        #endif
    }

    private nonisolated static func writeSegmentBody(
        outbox: SyncOutbox,
        context: WriteContext,
        ownLast: (sequence: UInt64, hash: String),
        snapshot: Bool
    ) throws
    -> (sequence: UInt64, hash: String) {
        try writeBlobsOffMain(outbox.blobs, context: context)
        let (first, firstOverflow) = ownLast.sequence.addingReportingOverflow(1)
        let countMinusOne = UInt64(max(0, outbox.records.count - 1))
        let (last, lastOverflow) = first.addingReportingOverflow(countMinusOne)
        guard !firstOverflow, !lastOverflow else {
            throw SyncError.malformed("sequence number overflow")
        }
        let url = context.layout.segment(context.identity.deviceID, first: first, last: last)
        try FileManager.default.createDirectory(
            at: context.layout.log(context.identity.deviceID),
            withIntermediateDirectories: true
        )
        let writer = try SyncSegmentWriter(partialURL: url.appendingPathExtension("partial"), context: .init(
            syncKey: context.found.key, vaultID: context.found.vault.vaultID, epoch: context.found.epoch,
            deviceID: context.identity.deviceID, device: context.identity.keys,
            previousManifestHash: ownLast.hash, isSnapshot: snapshot
        ))
        do {
            for (offset, record) in outbox.records.enumerated() {
                var numbered = record
                numbered.sequence = first + UInt64(offset)
                try writer.append(numbered)
            }
            try context.folderProbe.willWrite(url)
            #if os(macOS)
            let manifest = try writer.finish(to: url, now: context.now())
            #else
            let manifest = try writer.finish(to: url, now: context.now(), filePresenter: context.filePresenter)
            #endif
            return try (last, manifest.hash())
        } catch {
            writer.abandon()
            throw error
        }
    }

    private nonisolated static func writeBlobsOffMain(_ blobs: [String: Data], context: WriteContext) throws {
        guard !blobs.isEmpty else { return }
        let deviceID = context.identity.deviceID
        try FileManager.default.createDirectory(at: context.layout.blobs(deviceID), withIntermediateDirectories: true)
        for (name, payload) in blobs {
            let url = context.layout.blobs(deviceID).appendingPathComponent(SyncBlobFile.fileName(name))
            guard !FileManager.default.fileExists(atPath: url.path) else { continue }
            try context.folderProbe.willWrite(url)
            let sealed = try SyncBlobFile.seal(payload, name: name, syncKey: context.found.key)
            #if os(macOS)
            try context.folderProbe.write(sealed, to: url)
            #else
            try context.folderProbe.write(sealed, to: url, presenter: context.filePresenter)
            #endif
        }
    }

    @concurrent
    static func writeHeadOffMain(
        context: WriteContext,
        ownLast: (sequence: UInt64, hash: String),
        cursors: [String: UInt64]
    ) async throws {
        let head = SyncHead(
            deviceID: context.identity.deviceID, epoch: context.found.epoch, lastSequence: ownLast.sequence,
            lastManifestHash: ownLast.hash, cursors: cursors, writtenAt: context.now(),
            signerKeyID: context.identity.keys.publicKeys.keyID
        )
        let url = context.layout.head(context.identity.deviceID)
        let sealed = try head.sealed(syncKey: context.found.key, signedBy: context.identity.keys)
        #if os(macOS)
        try context.folderProbe.willWrite(url)
        try context.folderProbe.write(sealed, to: url)
        #else
        try await runCoordinated {
            try context.folderProbe.willWrite(url)
            try context.folderProbe.write(sealed, to: url, presenter: context.filePresenter)
        }
        #endif
    }

    @concurrent
    static func pendingSegmentsOffMain(
        logDirectory: URL,
        after done: UInt64,
        holes: [SyncHighWater.SequenceHole] = []
    ) async
    -> [String] {
        let names = segmentNames(in: logDirectory)
        return names.compactMap { name -> SegmentFile? in
            guard let range = sequenceRange(of: name) else { return nil }
            let fillsHole = holes.contains { $0.overlaps(first: range.first, last: range.last) }
            guard range.last > done || fillsHole else { return nil }
            return SegmentFile(name: name, first: range.first, last: range.last)
        }
        .sorted { ($0.first, $0.last, $0.name) < ($1.first, $1.last, $1.name) }
        .map(\.name)
    }

    public nonisolated static let maxSyncFileBytes = SyncSegmentWriter.maximumSegmentBytes
    public nonisolated static let defaultOutboxByteBudget = 32 * 1024 * 1024

    nonisolated static func isValidBlobName(_ name: String) -> Bool {
        name.count == 64 && name.unicodeScalars.allSatisfy {
            ($0.value >= 0x30 && $0.value <= 0x39) || ($0.value >= 0x61 && $0.value <= 0x66)
        }
    }

    nonisolated static func readBoundedRegularFile(at url: URL, maxBytes: Int = maxSyncFileBytes) -> Data? {
        BoundedRegularFile.data(at: url, maxBytes: maxBytes)
    }

    nonisolated static func readBoundedRegularFileChecked(
        at url: URL, maxBytes: Int = maxSyncFileBytes
    )
    -> BoundedRegularFile.Read {
        BoundedRegularFile.read(at: url, maxBytes: maxBytes)
    }

    @concurrent
    static func prefetchSegmentsOffMain(
        urls: [URL], isReadable: @Sendable (URL) -> Bool
    ) async {
        for url in urls {
            if Task.isCancelled { return }
            _ = isReadable(url)
        }
    }

    @concurrent
    static func verifySegmentOffMain(
        url: URL, found: SyncGroup, trust: SyncTrust, isReadable: @Sendable (URL) -> Bool
    ) async throws
    -> SegmentRead {
        guard isReadable(url) else { return .notHere }
        let data: Data
        switch readBoundedRegularFileChecked(at: url) {
        case let .data(bytes): data = bytes
        case .unavailable: return .notHere
        case .tooLarge: throw SyncError.malformed("segment exceeds size limit")
        }
        do {
            return try .verified(SyncSegmentReader.verify(
                data, syncKey: found.key, trust: trust, vaultID: found.vault.vaultID, epoch: found.epoch
            ))
        } catch SyncError.wrongEpoch {
            if let hint = SyncSegmentReader.epochHint(of: data), hint < found.epoch {
                return .olderEpoch
            }
            throw SyncError.wrongEpoch
        }
    }

    @concurrent
    static func loadSegmentPayloadsOffMain(
        verified: VerifiedSyncSegment,
        layout: SyncFolderLayout,
        device: String,
        found: SyncGroup,
        isReadable: @Sendable (URL) -> Bool
    ) async throws
    -> ([SyncRecord], [String: Data])? {
        let records = try verified.records()
        var out: [String: Data] = [:]
        var hasMissingBlob = false
        for record in records where record.kind == .item {
            guard let name = try record.decodeMetadata(SyncItemRecord.self).blobName,
                  isValidBlobName(name) else { continue }
            let url = layout.blobs(device).appendingPathComponent(SyncBlobFile.fileName(name))
            guard isReadable(url) else {
                hasMissingBlob = true
                continue
            }
            let data: Data
            switch readBoundedRegularFileChecked(at: url) {
            case let .data(bytes): data = bytes
            case .unavailable:
                hasMissingBlob = true
                continue
            case .tooLarge:
                throw SyncError.malformed("blob exceeds size limit")
            }
            if !hasMissingBlob {
                out[name] = try SyncBlobFile.open(data, name: name, syncKey: found.key)
            }
        }
        return hasMissingBlob ? nil : (records, out)
    }

    nonisolated static func segmentNames(in logDirectory: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: logDirectory.path)) ?? [])
            .filter { $0.hasSuffix(".pestolog") }.sorted()
    }

    /// The blob files a segment's clips name, or nil when the segment does not verify: its blobs must then stay.
    private nonisolated static func referencedBlobs(
        inSegmentAt url: URL, found: SyncGroup, trust: SyncTrust
    )
    -> Set<String>? {
        guard let data = readBoundedRegularFile(at: url),
              let verified = try? SyncSegmentReader.verify(
                  data, syncKey: found.key, trust: trust, vaultID: found.vault.vaultID, epoch: found.epoch
              ),
              let records = try? verified.records() else { return nil }
        return Set(records.lazy.filter { $0.kind == .item }.compactMap {
            try? $0.decodeMetadata(SyncItemRecord.self).blobName
        }.map(SyncBlobFile.fileName))
    }

    /// Verifies every newly written snapshot segment (`first >= fromSequence`) off the main actor before old segments
    /// are deleted. Returns the verified segment names and their referenced blob filenames, or `nil` if any fails.
    @concurrent
    static func verifySnapshotSegmentsOffMain(
        logDirectory: URL,
        fromSequence: UInt64,
        found: SyncGroup,
        trust: SyncTrust
    ) async
    -> (verifiedNames: Set<String>, referencedBlobs: Set<String>)? {
        let names = segmentNames(in: logDirectory)
            .filter { (sequenceRange(of: $0)?.first ?? 0) >= fromSequence }
        guard !names.isEmpty else { return nil }
        var referenced: Set<String> = []
        for name in names {
            guard let blobs = referencedBlobs(
                inSegmentAt: logDirectory.appendingPathComponent(name), found: found, trust: trust
            ) else { return nil }
            referenced.formUnion(blobs)
        }
        return (Set(names), referenced)
    }

    @concurrent
    static func removeUnreferencedBlobsOffMain(
        layout: SyncFolderLayout,
        deviceID: String,
        found: SyncGroup,
        trust: SyncTrust,
        alreadyVerified: Set<String> = [],
        alreadyReferenced: Set<String> = []
    ) async {
        var referenced = alreadyReferenced
        let logDirectory = layout.log(deviceID)
        for name in segmentNames(in: logDirectory) where !alreadyVerified.contains(name) {
            guard let blobs = referencedBlobs(
                inSegmentAt: logDirectory.appendingPathComponent(name), found: found, trust: trust
            ) else { return }
            referenced.formUnion(blobs)
        }
        let folder = layout.blobs(deviceID)
        for file in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            where file.hasSuffix(".pestoblob") && !referenced.contains(file)
        {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
    }
}
