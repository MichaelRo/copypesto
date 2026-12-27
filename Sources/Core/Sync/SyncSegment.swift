// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// A segment file: `PSTOSEG1`, a random file id, then sealed chunks (one per record) and a sealed, signed manifest.
/// Each chunk is `length u32 | nonce 12 | ciphertext | tag 16`, sealed under a key derived from the sync key and the
/// file
/// id, bound to this file and to its position, so a chunk moved to another file or place does not open.
enum SyncSegmentFormat {
    static let magic = Data("PSTOSEG1".utf8)
    static let fileIDLength = 16
    /// `PSTOSEG1`, the file id, then the epoch in the clear: a hint that lets a Mac skip a segment from an older epoch
    /// (written under a key it no longer uses) without calling it damaged. The signed manifest holds the real epoch.
    static let headerLength = 8 + fileIDLength + 4
    static let maximumChunk = SyncSegmentWriter.maximumSegmentBytes

    static func key(_ syncKey: SyncKey, fileID: Data) -> SymmetricKey {
        syncKey.subkey(salt: fileID, info: "pesto.sync.file.v1")
    }

    static func associatedData(fileID: Data, index: UInt32, isManifest: Bool) -> Data {
        var out = Data(SHA256.hash(data: magic + fileID))
        out.appendBigEndian(index)
        out.append(isManifest ? 1 : 0)
        return out
    }

    static func seal(_ plaintext: Data, key: SymmetricKey, fileID: Data, index: UInt32, isManifest: Bool) throws -> (
        chunk: Data, tag: Data
    ) {
        let box = try AES.GCM.seal(
            plaintext, using: key, authenticating: associatedData(fileID: fileID, index: index, isManifest: isManifest)
        )
        var chunk = Data()
        let body = box.nonce.withUnsafeBytes { Data($0) } + box.ciphertext + box.tag
        chunk.appendBigEndian(UInt32(body.count))
        chunk.append(body)
        return (chunk, Data(box.tag))
    }

    static func open(_ body: Data, key: SymmetricKey, fileID: Data, index: UInt32, isManifest: Bool) throws -> Data {
        guard body.count >= 28 else { throw SyncError.malformed("chunk") }
        let box = try AES.GCM.SealedBox(combined: body)
        do {
            return try AES.GCM.open(
                box, using: key, authenticating: associatedData(fileID: fileID, index: index, isManifest: isManifest)
            )
        } catch {
            throw SyncError.wrongKey
        }
    }
}

/// Writes a segment record by record to a `.partial` file and renames it when the manifest is down.
public final class SyncSegmentWriter {
    public struct Context {
        public var syncKey: SyncKey
        public var vaultID: Data
        public var epoch: UInt32
        public var deviceID: String
        public var device: SyncDeviceKeys
        public var previousManifestHash: String
        public var isSnapshot: Bool

        public init(
            syncKey: SyncKey, vaultID: Data, epoch: UInt32, deviceID: String, device: SyncDeviceKeys,
            previousManifestHash: String = SyncManifest.zeroHash, isSnapshot: Bool = false
        ) {
            self.syncKey = syncKey
            self.vaultID = vaultID
            self.epoch = epoch
            self.deviceID = deviceID
            self.device = device
            self.previousManifestHash = previousManifestHash
            self.isSnapshot = isSnapshot
        }
    }

    private let context: Context
    private let partialURL: URL
    private let handle: FileHandle
    private let fileID: Data
    private let key: SymmetricKey
    private var digest = SHA256()
    private var count = 0
    private var firstSequence: UInt64?
    private var lastSequence: UInt64 = 0

    public init(partialURL: URL, context: Context) throws {
        self.context = context
        self.partialURL = partialURL
        try? FileManager.default.removeItem(at: partialURL)
        guard FileManager.default.createFile(
            atPath: partialURL.path,
            contents: nil,
            attributes: [.posixPermissions: 0o600]
        ) else { throw SyncError.malformed("cannot create segment") }
        handle = try FileHandle(forWritingTo: partialURL)
        fileID = Data((0..<SyncSegmentFormat.fileIDLength).map { _ in UInt8.random(in: 0...255) })
        key = SyncSegmentFormat.key(context.syncKey, fileID: fileID)
        var epochHint = Data()
        epochHint.appendBigEndian(context.epoch)
        try handle.write(contentsOf: SyncSegmentFormat.magic + fileID + epochHint)
    }

    public func append(_ record: SyncRecord) throws {
        if let last = firstSequence.map({ _ in lastSequence }), record.sequence != last + 1 {
            throw SyncError.malformed("sequence gap")
        }
        let sealed = try SyncSegmentFormat.seal(
            record.serialized(), key: key, fileID: fileID, index: UInt32(count), isManifest: false
        )
        try handle.write(contentsOf: sealed.chunk)
        digest.update(data: sealed.tag)
        firstSequence = firstSequence ?? record.sequence
        lastSequence = record.sequence
        count += 1
    }

    /// Single source of truth for the maximum sync segment size accepted by both writer and reader.
    public static let maximumSegmentBytes = 64 * 1024 * 1024

    /// Seals the manifest, flushes, and moves the file to `finalURL`. Returns the manifest, whose hash chains the next.
    @discardableResult
    public func finish(
        to finalURL: URL,
        now: Date = .now,
        maxBytes: Int = SyncSegmentWriter.maximumSegmentBytes
    ) throws
    -> SyncManifest {
        #if os(macOS)
        try finishWriting(to: finalURL, now: now, maxBytes: maxBytes)
        #else
        try finish(to: finalURL, now: now, maxBytes: maxBytes, filePresenter: nil)
        #endif
    }

    #if !os(macOS)
    @discardableResult
    public func finish(
        to finalURL: URL,
        now: Date = .now,
        maxBytes: Int = SyncSegmentWriter.maximumSegmentBytes,
        filePresenter: (any NSFilePresenter)?
    ) throws
    -> SyncManifest {
        try finishWriting(to: finalURL, now: now, maxBytes: maxBytes, filePresenter: filePresenter)
    }
    #endif

    #if os(macOS)
    private func finishWriting(to finalURL: URL, now: Date, maxBytes: Int) throws -> SyncManifest {
        try sealAndClose(now: now, maxBytes: maxBytes) {
            try? FileManager.default.removeItem(at: finalURL)
            try FileManager.default.moveItem(at: partialURL, to: finalURL)
        }
    }
    #else
    private func finishWriting(
        to finalURL: URL,
        now: Date,
        maxBytes: Int,
        filePresenter: (any NSFilePresenter)?
    ) throws
    -> SyncManifest {
        try sealAndClose(now: now, maxBytes: maxBytes) {
            var coordError: NSError?
            var moveError: (any Error)?
            let sourceURL = partialURL
            NSFileCoordinator(filePresenter: filePresenter).coordinate(
                writingItemAt: finalURL,
                options: .forReplacing,
                error: &coordError
            ) { coordinatedURL in
                do {
                    try? FileManager.default.removeItem(at: coordinatedURL)
                    try FileManager.default.moveItem(at: sourceURL, to: coordinatedURL)
                } catch {
                    moveError = error
                }
            }
            if let coordError { throw coordError }
            if let moveError { throw moveError }
        }
    }
    #endif

    private func sealAndClose(now: Date, maxBytes: Int, moveToFinal: () throws -> Void) throws -> SyncManifest {
        guard let first = firstSequence else { throw SyncError.malformed("empty segment") }
        let manifest = try SyncManifest(
            vaultID: context.vaultID.hexString, deviceID: context.deviceID, epoch: context.epoch,
            firstSequence: first, lastSequence: lastSequence, recordCount: count,
            bodyDigest: Data(digest.finalize()).hexString, previousManifestHash: context.previousManifestHash,
            createdAt: now, signerKeyID: context.device.publicKeys.keyID,
            snapshot: context.isSnapshot ? true : nil
        ).signed(by: context.device)
        let sealed = try SyncSegmentFormat.seal(
            SyncManifest.canonical(manifest), key: key, fileID: fileID, index: UInt32(count), isManifest: true
        )
        try handle.write(contentsOf: sealed.chunk)
        let totalBytes = try handle.offset()
        guard totalBytes <= UInt64(maxBytes) else {
            throw SyncError.malformed("segment exceeds size limit")
        }
        try handle.synchronize()
        try handle.close()
        try moveToFinal()
        return manifest
    }

    public func abandon() {
        try? handle.close()
        try? FileManager.default.removeItem(at: partialURL)
    }
}

/// A segment whose every chunk opened, whose manifest is signed by a trusted device and whose digest matches.
public struct VerifiedSyncSegment: Sendable {
    public let manifest: SyncManifest
    private let chunks: [Data]

    init(manifest: SyncManifest, chunks: [Data]) {
        self.manifest = manifest
        self.chunks = chunks
    }

    public func records() throws -> [SyncRecord] {
        var expected = manifest.firstSequence
        return try chunks.map { plaintext in
            let record = try SyncRecord.parse(plaintext)
            guard record.sequence == expected, record.stamp.deviceID == manifest.deviceID else {
                throw SyncError.malformed("record out of order")
            }
            expected += 1
            return record
        }
    }
}

public enum SyncSegmentReader {
    /// Returns the cleartext epoch hint from the segment header, or nil if the header is missing/malformed.
    public static func epochHint(of data: Data) -> UInt32? {
        let header = SyncSegmentFormat.headerLength
        guard data.count > header, data.prefix(SyncSegmentFormat.magic.count) == SyncSegmentFormat.magic else {
            return nil
        }
        var hint = ByteReader(data.subdata(in: header - 4..<header))
        return try? hint.u32()
    }

    /// Opens and authenticates a segment. A wrong key, a changed byte, a truncated file, a chunk moved from another
    /// file, a manifest signed by a device that is not trusted, or one for another vault or epoch, all throw.
    public static func verify(
        _ data: Data, syncKey: SyncKey, trust: SyncTrust, vaultID: Data, epoch: UInt32
    ) throws
    -> VerifiedSyncSegment {
        let header = SyncSegmentFormat.headerLength
        guard data.count > header, data.prefix(SyncSegmentFormat.magic.count) == SyncSegmentFormat.magic else {
            throw SyncError.malformed("not a segment")
        }
        let fileID = data
            .subdata(in: SyncSegmentFormat.magic.count..<SyncSegmentFormat.magic.count + SyncSegmentFormat.fileIDLength)
        var hint = ByteReader(data.subdata(in: header - 4..<header))
        guard try hint.u32() == epoch else { throw SyncError.wrongEpoch }
        let key = SyncSegmentFormat.key(syncKey, fileID: fileID)
        var reader = ByteReader(data.suffix(from: data.startIndex + header))
        var bodies: [Data] = []
        var tags = SHA256()
        var index: UInt32 = 0
        var manifestPlain: Data?
        var sawEnd = false
        while !sawEnd {
            let length = try Int(reader.u32())
            guard length >= 28,
                  length <= SyncSegmentFormat.maximumChunk else { throw SyncError.malformed("chunk length") }
            let body = try reader.bytes(length)
            if reader.isAtEnd {
                manifestPlain = try SyncSegmentFormat.open(
                    body,
                    key: key,
                    fileID: fileID,
                    index: index,
                    isManifest: true
                )
                sawEnd = true
            } else {
                try bodies.append(SyncSegmentFormat.open(
                    body,
                    key: key,
                    fileID: fileID,
                    index: index,
                    isManifest: false
                ))
                tags.update(data: body.suffix(16))
                index += 1
            }
        }
        guard let manifestPlain else { throw SyncError.malformed("no manifest") }
        let manifest = try SyncManifest.decode(manifestPlain)
        guard manifest.version == 1 else { throw SyncError.unsupportedVersion }
        guard manifest.vaultID == vaultID.hexString else { throw SyncError.wrongVault }
        guard manifest.epoch == epoch else { throw SyncError.wrongEpoch }
        try manifest.verify(trust: trust)
        guard manifest.recordCount == bodies.count, manifest.bodyDigest == Data(tags.finalize()).hexString else {
            throw SyncError.malformed("digest")
        }
        return VerifiedSyncSegment(manifest: manifest, chunks: bodies)
    }
}
