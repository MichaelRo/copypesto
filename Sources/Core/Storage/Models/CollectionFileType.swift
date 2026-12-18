// SPDX-License-Identifier: MIT
import Compression
import Foundation
import UniformTypeIdentifiers

/// The `.pesto` file a collection is shared as (ADR 0011): declared in Info.plist as `public.data` (not `public.json`,
/// so messaging apps show a clean document tile rather than dumping raw JSON). Version 3 wraps the JSON payload in a
/// compact `PSTO` zlib-compressed binary envelope; imports remain backward-compatible with v1/v2 plain JSON files.
public enum CollectionFileType {
    public static let fileExtension = "pesto"
    public static let identifier = "\(AppIdentity.bundleID).collection"
    /// Files an import accepts: the new type and the plain `.json` that earlier versions wrote.
    public static let importableExtensions: Set<String> = [fileExtension, "json"]
    /// Six-byte binary envelope header: ASCII "PSTO" + big-endian format version (3).
    static let envelopeMagic = Data([0x50, 0x53, 0x54, 0x4F])
    static let envelopeVersion: UInt16 = 3
    private static let headerLength = 6

    public static var utType: UTType {
        UTType(identifier) ?? UTType(exportedAs: identifier, conformingTo: .data)
    }

    public static var importableTypes: [UTType] {
        [utType, .json]
    }

    /// Wraps JSON collection bytes in the compact `PSTO` v3 binary envelope so share targets treat it as an opaque
    /// document rather than plain text.
    public static func pack(_ jsonData: Data) throws -> Data {
        let compressed = try (jsonData as NSData).compressed(using: .zlib) as Data
        var out = Data(capacity: headerLength + compressed.count)
        out.append(envelopeMagic)
        out.append(UInt8(envelopeVersion >> 8))
        out.append(UInt8(envelopeVersion & 0xFF))
        out.append(compressed)
        return out
    }

    /// Unpacks a `PSTO` binary envelope with a strict output byte cap (guarding against decompression bombs), or
    /// returns legacy v1/v2 plain JSON bytes unchanged (subject to the same cap).
    public static func unpack(_ data: Data, maxOutputBytes: Int = HistoryExporter.maxImportBytes) throws -> Data {
        guard maxOutputBytes >= 0 else { throw HistoryExporter.ImportError.fileTooLarge }
        guard data.starts(with: envelopeMagic) else {
            guard data.count <= maxOutputBytes else { throw HistoryExporter.ImportError.fileTooLarge }
            return data
        }
        guard data.count > headerLength else { throw CocoaError(.fileReadCorruptFile) }
        let start = data.startIndex
        let version = (UInt16(data[start + 4]) << 8) | UInt16(data[start + 5])
        guard version == envelopeVersion else { throw HistoryExporter.ImportError.unsupportedVersion }
        let compressed = Data(data.dropFirst(headerLength))
        return try boundedZlibDecompress(compressed, maxOutputBytes: maxOutputBytes)
    }

    private static func boundedZlibDecompress(_ compressed: Data, maxOutputBytes: Int) throws -> Data {
        let chunkSize = 64 * 1024
        let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { dstBuffer.deallocate() }

        var output = Data()
        try compressed.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.bindMemory(to: UInt8.self).baseAddress, !rawBuffer.isEmpty else {
                throw CocoaError(.fileReadCorruptFile)
            }
            var stream = compression_stream(
                dst_ptr: dstBuffer,
                dst_size: chunkSize,
                src_ptr: base,
                src_size: rawBuffer.count,
                state: nil
            )
            let initStatus = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
            guard initStatus != COMPRESSION_STATUS_ERROR else { throw CocoaError(.fileReadCorruptFile) }
            defer { compression_stream_destroy(&stream) }
            stream.src_ptr = base
            stream.src_size = rawBuffer.count
            while true {
                let prevSrcSize = stream.src_size
                stream.dst_ptr = dstBuffer
                stream.dst_size = chunkSize
                let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunkSize - stream.dst_size
                if produced > 0 {
                    guard produced <= maxOutputBytes - output.count else {
                        throw HistoryExporter.ImportError.fileTooLarge
                    }
                    output.append(dstBuffer, count: produced)
                }
                switch status {
                case COMPRESSION_STATUS_OK:
                    guard produced > 0 || stream.src_size < prevSrcSize else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    continue
                case COMPRESSION_STATUS_END:
                    guard stream.src_size == 0 else { throw CocoaError(.fileReadCorruptFile) }
                    return
                default:
                    throw CocoaError(.fileReadCorruptFile)
                }
            }
        }
        return output
    }

    public enum OpenVerdict: Equatable, Sendable {
        case accept
        case notACollectionFile
        case tooLarge
    }

    /// Whether a file handed to the app (Finder, AirDrop, a double click) is worth showing the person. Decided from the
    /// name and the size alone; nothing is read.
    public static func openVerdict(for url: URL) -> OpenVerdict {
        guard url.isFileURL, importableExtensions.contains(url.pathExtension.lowercased()) else {
            return .notACollectionFile
        }
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path)
        guard attributes?[.type] as? FileAttributeType == .typeRegular else { return .notACollectionFile }
        let size = attributes?[.size] as? Int ?? 0
        return size > HistoryExporter.maxImportBytes ? .tooLarge : .accept
    }

    public struct Summary: Equatable, Sendable {
        public let name: String
        public let clipCount: Int
        /// Clips an import can add: not a file reference, and a kind it can read.
        public let importableCount: Int
        public let importableUnpinnedCount: Int
    }

    /// The collection's name and how many clips a file holds, for the question asked before an import. Throws for a
    /// file that is not a collection file, is from a newer version or holds more clips than a file may.
    public static func summary(of data: Data) throws -> Summary {
        guard data.count <= HistoryExporter.maxImportBytes else { throw HistoryExporter.ImportError.fileTooLarge }
        let json = try unpack(data, maxOutputBytes: HistoryExporter.maxImportBytes)
        let outline = try JSONDecoder().decode(CollectionOutline.self, from: json)
        guard outline.version <= CollectionFilePolicy.currentVersion else {
            throw HistoryExporter.ImportError.unsupportedVersion
        }
        guard outline.items.count <= CollectionFilePolicy.maxClips else {
            throw HistoryExporter.ImportError.tooManyRecords
        }
        let importable = outline.items.filter(\.isImportable)
        let name = CollectionFilePolicy.sanitizedName(outline.collection.name)
        return Summary(
            name: name.isEmpty ? CollectionFilePolicy.defaultName : name,
            clipCount: outline.items.count,
            importableCount: importable.count,
            importableUnpinnedCount: importable.count(where: { $0.isPinned != true })
        )
    }

    public static func summary(ofFile url: URL) throws -> Summary {
        try summary(of: HistoryExporter.boundedContents(of: url))
    }
}

private struct CollectionOutline: Decodable {
    struct Board: Decodable { let name: String }
    struct Entry: Decodable {
        let type: String?
        let payloadType: String?
        let isPinned: Bool?

        var isImportable: Bool {
            if payloadType == CollectionFilePolicy.fileURLType { return false }
            return payloadType != nil || HistoryExporter.isTextual(type ?? "text")
        }
    }

    let version: Int
    let collection: Board
    let items: [Entry]
}
