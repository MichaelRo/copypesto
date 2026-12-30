// SPDX-License-Identifier: MIT
import Foundation

/// One thing shared to Pesto, as it is sealed into the inbox: text (a link is its text) or a picture's bytes.
public struct InboxItem: Equatable, Sendable {
    public let typeIdentifier: String
    public let payload: Data
    public let createdAt: Date
    public let sourceImageURL: URL?
    public let origin: Origin
    public let collectionID: UUID?

    /// Where an item came from: the share sheet, or a copy the keyboard saw (ADR 0022), which may have come from
    /// another device.
    public enum Origin: Equatable, Sendable {
        case share
        case clipboard(isRemote: Bool)
    }

    public init(
        typeIdentifier: String, payload: Data, createdAt: Date, sourceImageURL: URL? = nil, origin: Origin = .share,
        collectionID: UUID? = nil
    ) {
        self.typeIdentifier = typeIdentifier
        self.payload = payload
        self.createdAt = createdAt
        self.sourceImageURL = sourceImageURL
        self.origin = origin
        self.collectionID = collectionID
    }

    public func from(_ origin: Origin) -> InboxItem {
        InboxItem(
            typeIdentifier: typeIdentifier, payload: payload, createdAt: createdAt, sourceImageURL: sourceImageURL,
            origin: origin, collectionID: collectionID
        )
    }

    public func intoCollection(_ id: UUID?) -> InboxItem {
        InboxItem(
            typeIdentifier: typeIdentifier, payload: payload, createdAt: createdAt, sourceImageURL: sourceImageURL,
            origin: origin, collectionID: id
        )
    }

    public static func text(_ text: String, at date: Date = .now) -> InboxItem? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return InboxItem(typeIdentifier: InboxPolicy.textTypeIdentifier, payload: Data(text.utf8), createdAt: date)
    }

    public static func link(_ url: URL, at date: Date = .now) -> InboxItem? {
        guard url.scheme != nil, !url.isFileURL else { return nil }
        return text(url.absoluteString, at: date)
    }

    public static func pdf(_ data: Data, at date: Date = .now) -> InboxItem? {
        guard !data.isEmpty else { return nil }
        return InboxItem(typeIdentifier: InboxPolicy.pdfTypeIdentifier, payload: data, createdAt: date)
    }

    public static func collectionFile(_ data: Data, at date: Date = .now) -> InboxItem? {
        guard !data.isEmpty else { return nil }
        return InboxItem(typeIdentifier: InboxPolicy.collectionFileTypeIdentifier, payload: data, createdAt: date)
    }

    public static func fileReference(_ url: URL, at date: Date = .now) -> InboxItem? {
        guard url.isFileURL else { return nil }
        let encoded = FileClip.encode([url])
        guard !encoded.isEmpty else { return nil }
        return InboxItem(
            typeIdentifier: InboxPolicy.fileURLTypeIdentifier,
            payload: Data(encoded.utf8),
            createdAt: date
        )
    }

    public var text: String? {
        typeIdentifier == InboxPolicy.textTypeIdentifier ? String(data: payload, encoding: .utf8) : nil
    }

    public var fileURLText: String? {
        typeIdentifier == InboxPolicy.fileURLTypeIdentifier ? String(data: payload, encoding: .utf8) : nil
    }

    /// The item as accepted on either side: a known type, inside its limit, and text that is UTF-8 and not blank.
    public func validated() throws -> InboxItem {
        guard InboxPolicy.accepts(typeIdentifier: typeIdentifier), !payload.isEmpty else {
            throw InboxError.unsupported
        }
        guard payload.count <= InboxPolicy.limit(forTypeIdentifier: typeIdentifier) else { throw InboxError.tooLarge }
        if typeIdentifier == InboxPolicy.textTypeIdentifier {
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw InboxError.unsupported
            }
        } else if typeIdentifier == InboxPolicy.fileURLTypeIdentifier {
            guard let fileURLText, !FileClip.urls(from: fileURLText).isEmpty else {
                throw InboxError.unsupported
            }
        }
        if let sourceImageURL {
            guard Self.isWebURL(sourceImageURL),
                  sourceImageURL.absoluteString.utf8.count <= Int(UInt16.max) else
            {
                throw InboxError.unsupported
            }
        }
        return self
    }

    /// version, milliseconds since 1970, the type's length and bytes, flags (v3/v4), optional sourceImageURL (v2, and
    /// v3/v4 when its flag says so), optional 16-byte target collection UUID (v4 when its flag says so), then payload.
    /// Shares without a target collection keep v1 or v2 for backwards compatibility.
    func plaintext() throws -> Data {
        let type = Data(typeIdentifier.utf8)
        guard type.count <= InboxPolicy.maxTypeIdentifierBytes else { throw InboxError.unsupported }
        let formatVersion: UInt8 = if collectionID != nil {
            Self.version4
        } else {
            switch origin {
            case .clipboard: Self.version3
            case .share: sourceImageURL == nil ? Self.version1 : Self.version2
            }
        }
        var out = Data([formatVersion])
        let millis = UInt64(bitPattern: Int64((createdAt.timeIntervalSince1970 * 1000).rounded()))
        out.append(contentsOf: (0..<8).reversed().map { UInt8(truncatingIfNeeded: millis >> (8 * $0)) })
        out.append(contentsOf: [UInt8(type.count >> 8), UInt8(truncatingIfNeeded: type.count)])
        out.append(type)
        if formatVersion == Self.version3 || formatVersion == Self.version4 {
            var flags: UInt8 = 0
            if case let .clipboard(isRemote) = origin {
                flags |= Flags.clipboard | (isRemote ? Flags.remote : 0)
            }
            if sourceImageURL != nil { flags |= Flags.source }
            if collectionID != nil { flags |= Flags.collection }
            out.append(flags)
        }
        if let sourceImageURL {
            let urlData = Data(sourceImageURL.absoluteString.utf8)
            guard urlData.count <= Int(UInt16.max) else { throw InboxError.unsupported }
            out.append(contentsOf: [UInt8(urlData.count >> 8), UInt8(truncatingIfNeeded: urlData.count)])
            out.append(urlData)
        }
        if let collectionID {
            withUnsafeBytes(of: collectionID.uuid) { out.append(contentsOf: $0) }
        }
        out.append(payload)
        return out
    }

    private struct ParsedFlags {
        let origin: Origin
        let hasSource: Bool
        let hasCollection: Bool
        let nextOffset: Int
    }

    private static func parseFlags(
        formatVersion: UInt8, bytes: Data, typeEnd: Int
    ) throws
    -> ParsedFlags {
        if formatVersion == version1 {
            return ParsedFlags(origin: .share, hasSource: false, hasCollection: false, nextOffset: typeEnd)
        }
        if formatVersion == version2 {
            return ParsedFlags(origin: .share, hasSource: true, hasCollection: false, nextOffset: typeEnd)
        }
        guard bytes.count > typeEnd else { throw InboxError.damaged }
        let flags = bytes[typeEnd]
        if formatVersion == version3 {
            guard flags & ~Flags.v3Known == 0, flags & Flags.clipboard != 0 else { throw InboxError.damaged }
            return ParsedFlags(
                origin: .clipboard(isRemote: flags & Flags.remote != 0),
                hasSource: flags & Flags.source != 0,
                hasCollection: false,
                nextOffset: typeEnd + 1
            )
        }
        guard flags & ~Flags.v4Known == 0 else { throw InboxError.damaged }
        let origin: Origin
        if flags & Flags.clipboard != 0 {
            origin = .clipboard(isRemote: flags & Flags.remote != 0)
        } else {
            guard flags & Flags.remote == 0 else { throw InboxError.damaged }
            origin = .share
        }
        return ParsedFlags(
            origin: origin,
            hasSource: flags & Flags.source != 0,
            hasCollection: flags & Flags.collection != 0,
            nextOffset: typeEnd + 1
        )
    }

    private static func parseURL(from bytes: Data, at start: Int) throws -> (URL, Int) {
        guard bytes.count >= start + 2 else { throw InboxError.damaged }
        let urlLength = Int(bytes.readBigEndianUInt16(at: start))
        let urlEnd = start + 2 + urlLength
        guard urlLength > 0, bytes.count >= urlEnd,
              let urlString = String(data: bytes.subdata(in: (start + 2)..<urlEnd), encoding: .utf8),
              let parsed = URL(string: urlString),
              Self.isWebURL(parsed) else { throw InboxError.damaged }
        return (parsed, urlEnd)
    }

    private static func parseUUID(from bytes: Data, at start: Int) throws -> (UUID, Int) {
        let end = start + 16
        guard bytes.count >= end else { throw InboxError.damaged }
        let raw: uuid_t = (
            bytes[start], bytes[start + 1], bytes[start + 2], bytes[start + 3],
            bytes[start + 4], bytes[start + 5], bytes[start + 6], bytes[start + 7],
            bytes[start + 8], bytes[start + 9], bytes[start + 10], bytes[start + 11],
            bytes[start + 12], bytes[start + 13], bytes[start + 14], bytes[start + 15]
        )
        return (UUID(uuid: raw), end)
    }

    public static func parse(plaintext data: Data) throws -> InboxItem {
        let bytes = Data(data)
        guard bytes.count > 11 else { throw InboxError.damaged }
        let formatVersion = bytes[0]
        guard [version1, version2, version3, version4].contains(formatVersion) else { throw InboxError.damaged }
        let millis = Int64(bitPattern: bytes.readBigEndianUInt64(at: 1))
        let typeLength = Int(bytes.readBigEndianUInt16(at: 9))
        let typeEnd = 11 + typeLength
        guard typeLength <= InboxPolicy.maxTypeIdentifierBytes, bytes.count >= typeEnd,
              let type = String(data: bytes.subdata(in: 11..<typeEnd), encoding: .utf8) else
        {
            throw InboxError.damaged
        }
        let parsedFlags = try parseFlags(formatVersion: formatVersion, bytes: bytes, typeEnd: typeEnd)
        var payloadStart = parsedFlags.nextOffset
        var sourceImageURL: URL?
        if parsedFlags.hasSource {
            (sourceImageURL, payloadStart) = try parseURL(from: bytes, at: payloadStart)
        }
        var collectionID: UUID?
        if parsedFlags.hasCollection {
            (collectionID, payloadStart) = try parseUUID(from: bytes, at: payloadStart)
        }
        return InboxItem(
            typeIdentifier: type, payload: bytes.subdata(in: payloadStart..<bytes.count),
            createdAt: Date(timeIntervalSince1970: Double(millis) / 1000),
            sourceImageURL: sourceImageURL, origin: parsedFlags.origin, collectionID: collectionID
        )
    }

    private static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return false }
        return url.host?.isEmpty == false
    }

    private static let version1: UInt8 = 1
    private static let version2: UInt8 = 2
    private static let version3: UInt8 = 3
    private static let version4: UInt8 = 4

    private enum Flags {
        static let clipboard: UInt8 = 1 << 0
        static let remote: UInt8 = 1 << 1
        static let source: UInt8 = 1 << 2
        static let collection: UInt8 = 1 << 3
        static let v3Known: UInt8 = clipboard | remote | source
        static let v4Known: UInt8 = clipboard | remote | source | collection
    }
}

private extension Data {
    func readBigEndianUInt64(at offset: Int) -> UInt64 {
        (0..<8).reduce(UInt64(0)) { ($0 << 8) | UInt64(self[offset + $1]) }
    }

    func readBigEndianUInt16(at offset: Int) -> UInt16 {
        (UInt16(self[offset]) << 8) | UInt16(self[offset + 1])
    }
}
