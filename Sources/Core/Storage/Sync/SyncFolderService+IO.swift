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
        case otherEpoch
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

    @concurrent
    static func recoverOwnLogOffMain(
        layout: SyncFolderLayout,
        deviceID: String,
        found: SyncGroup,
        knownEnd: SyncHighWater.OwnLogEnd?,
        isReadable: @Sendable (URL) -> Bool
    ) async throws
    -> OwnLogRead {
        let logDir = layout.log(deviceID)
        let rawNames: [String] = if FileManager.default.fileExists(atPath: logDir.path) {
            try FileManager.default.contentsOfDirectory(atPath: logDir.path)
        } else {
            []
        }
        let parsed = rawNames
            .filter { $0.hasSuffix(".pestolog") }
            .compactMap { name -> SegmentFile? in
                guard let range = sequenceRange(of: name) else { return nil }
                return SegmentFile(name: name, first: range.first, last: range.last)
            }
            .sorted { ($0.first, $0.last, $0.name) < ($1.first, $1.last, $1.name) }

        var expectedSequence = (knownEnd?.epoch == found.epoch ? knownEnd?.sequence : nil) ?? 0
        let headURL = layout.head(deviceID)
        if FileManager.default.fileExists(atPath: headURL.path), isReadable(headURL),
           let headData = SyncSmallFile.read(headURL),
           let head = try? SyncHead.open(
               headData, syncKey: found.key, trust: found.trust, deviceID: deviceID, epoch: found.epoch
           )
        {
            expectedSequence = max(expectedSequence, head.lastSequence)
        }

        guard let last = parsed.last else {
            return expectedSequence > 0 ? .notHere : .empty
        }
        if last.last < expectedSequence { return .notHere }

        let url = logDir.appendingPathComponent(last.name)
        guard isReadable(url) else { return .notHere }
        let data: Data
        switch readBoundedRegularFileChecked(at: url, maxBytes: maxSyncFileBytes) {
        case let .data(bytes): data = bytes
        case .unavailable: return .notHere
        case .tooLarge: throw SyncError.malformed("segment exceeds size limit")
        }
        var hash = SyncManifest.zeroHash
        do {
            let verified = try SyncSegmentReader.verify(
                data, syncKey: found.key, trust: found.trust, vaultID: found.vault.vaultID, epoch: found.epoch
            )
            hash = try verified.manifest.hash()
        } catch SyncError.wrongEpoch {
            if expectedSequence > 0 { return .notHere }
            hash = SyncManifest.zeroHash
        }
        return .end(sequence: last.last, hash: hash)
    }

    @concurrent
    static func writeSegmentOffMain(
        outbox: SyncOutbox,
        context: WriteContext,
        ownLast: (sequence: UInt64, hash: String),
        snapshot: Bool
    ) async throws
    -> (sequence: UInt64, hash: String) {
        try writeBlobsOffMain(
            outbox.blobs, context.found, layout: context.layout,
            deviceID: context.identity.deviceID, folderProbe: context.folderProbe
        )
        let first = ownLast.sequence + 1
        let last = first + UInt64(outbox.records.count) - 1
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
            let manifest = try writer.finish(to: url, now: context.now())
            return try (last, manifest.hash())
        } catch {
            writer.abandon()
            throw error
        }
    }

    nonisolated static func writeBlobsOffMain(
        _ blobs: [String: Data],
        _ found: SyncGroup,
        layout: SyncFolderLayout,
        deviceID: String,
        folderProbe: FolderProbe
    ) throws {
        guard !blobs.isEmpty else { return }
        try FileManager.default.createDirectory(at: layout.blobs(deviceID), withIntermediateDirectories: true)
        for (name, payload) in blobs {
            let url = layout.blobs(deviceID).appendingPathComponent(SyncBlobFile.fileName(name))
            guard !FileManager.default.fileExists(atPath: url.path) else { continue }
            try folderProbe.willWrite(url)
            try folderProbe.writeData(SyncBlobFile.seal(payload, name: name, syncKey: found.key), url)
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
        try context.folderProbe.willWrite(url)
        try context.folderProbe.writeData(
            head.sealed(syncKey: context.found.key, signedBy: context.identity.keys), url
        )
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

    enum BoundedFileRead {
        case data(Data)
        case unavailable
        case tooLarge
    }

    nonisolated static func isValidBlobName(_ name: String) -> Bool {
        name.count == 64 && name.unicodeScalars.allSatisfy {
            ($0.value >= 0x30 && $0.value <= 0x39) || ($0.value >= 0x61 && $0.value <= 0x66)
        }
    }

    nonisolated static func readBoundedRegularFile(at url: URL, maxBytes: Int = maxSyncFileBytes) -> Data? {
        if case let .data(data) = readBoundedRegularFileChecked(at: url, maxBytes: maxBytes) { return data }
        return nil
    }

    nonisolated static func readBoundedRegularFileChecked(
        at url: URL, maxBytes: Int = maxSyncFileBytes
    )
    -> BoundedFileRead {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { return .unavailable }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size >= 0 else { return .unavailable }
        guard info.st_size <= Int64(maxBytes) else { return .tooLarge }
        let size = Int(info.st_size)
        guard size > 0 else { return .data(Data()) }
        var buffer = Data(count: size)
        let ok = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            var offset = 0
            while offset < size {
                let n = Darwin.read(fd, base.advanced(by: offset), size - offset)
                if n > 0 {
                    offset += n
                } else if n < 0, errno == EINTR {
                    continue
                } else {
                    return false
                }
            }
            return true
        }
        return ok ? .data(buffer) : .unavailable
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
            return .otherEpoch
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
