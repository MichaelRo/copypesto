// SPDX-License-Identifier: MIT
import Foundation

/// What a person edited about a clip, as the other Macs read it.
public struct SyncCuration: Codable, Equatable, Sendable {
    public var customTitle: String?
    public var userNote: String?
    public var tags: [String] = []
    public var customSymbolName: String?
    /// The clip's color mark (ADR 0015). Absent from records written before it existed. A build that predates it
    /// drops it when it writes the clip again.
    public var mark: ClipMark?
    public var collectionID: UUID?
    public var collectionOrder: Int?
    /// When the clip was first copied, once a use has moved its `timestamp` on (ADR 0007). Absent from records
    /// written before it existed and for a clip never used.
    public var copiedAt: Date?
    /// When the person last copied this clip again on the sending device, which moves it to the front on the others
    /// (ADR 0017). A paste never sets it. Absent until the first time; a build that predates it ignores it.
    public var copiedAgainAt: Date?
    public var isPinned = false
    public var expiresAt: Date?
    /// Whether the clip is flagged as sensitive/NSFW (either by screening or manually). Optional for older logs.
    public var isNSFW: Bool?
    /// The clip's secret verdict as the sending device holds it (`SensitivityCategory.rawValue`, ADR 0003), so a
    /// choice no scan can reproduce stays hidden on the other device. Absent from records written before it existed
    /// and for a clip that holds no secret; never `credential`. A build that predates it ignores it.
    public var sensitivity: String?
    /// When `userNote` was last edited, for deterministic concurrent-note merging (ADR 0017). Absent on older records.
    public var noteEdited: SyncStamp?
    /// Causal version vector for `userNote` edits (ADR 0017). Absent on older records.
    public var noteVersions: [String: UInt64]?

    public init() {}
}

/// A clip as a record says it: the metadata; the bytes are the record's payload (or a blob file, named by `blobName`).
/// Every change to a clip is a whole item record with a later stamp, so a record never depends on one before it.
public struct SyncItemRecord: Codable, Equatable, Sendable {
    public var id: UUID
    public var plainHash: String
    public var mimeType: String
    public var timestamp: Date
    public var sourceBundleID: String?
    public var sourceAppName: String?
    /// The source app's icon color, `#RRGGBB` (ADR 0013). Absent from records written before it existed.
    public var sourceColorHex: String?
    public var isRemote = false
    public var blobName: String?
    public var curation = SyncCuration()
    /// When the clip's words and curation last changed, in a record written because the clip was only copied again
    /// (ADR 0017). Absent when the record's own stamp says it. A build that predates it goes by the record's stamp.
    public var edited: SyncStamp?
    /// When the clip's text body was last edited, distinct from curation edits (ADR 0017). Absent on older records.
    public var textEdited: SyncStamp?
    /// Causal version vector for text edits on this clip (ADR 0017). Absent on older records.
    public var textVersions: [String: UInt64]?

    /// Never later than the record, whatever it claims.
    public func editStamp(in record: SyncStamp) -> SyncStamp {
        edited.map { min($0, record) } ?? record
    }

    /// Never later than the record, whatever it claims.
    public func textEditStamp(in record: SyncStamp) -> SyncStamp? {
        textEdited.map { min($0, record) }
    }

    public init(id: UUID, plainHash: String, mimeType: String, timestamp: Date) {
        self.id = id
        self.plainHash = plainHash
        self.mimeType = mimeType
        self.timestamp = timestamp
    }
}

public struct SyncCollectionRecord: Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var symbolName: String
    public var colorHex: String
    public var sortOrder: Int
    public var isSmart: Bool
    public var smartPredicateData: Data?
    public var schemaVersion: Int
    public var triggerBundleID: String?

    public init(
        id: UUID, name: String, symbolName: String, colorHex: String, sortOrder: Int, isSmart: Bool,
        smartPredicateData: Data?, schemaVersion: Int, triggerBundleID: String?
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.isSmart = isSmart
        self.smartPredicateData = smartPredicateData
        self.schemaVersion = schemaVersion
        self.triggerBundleID = triggerBundleID
    }
}

/// A deletion, or a withdrawal of a clip that must not be in the log. The record's stamp says when.
public struct SyncTombstoneRecord: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case item
        case collection
    }

    public var id: UUID
    public var kind: Kind
    public var plainHash: String?
    /// True when Clear History took the clip: a pinned or filed copy stays, and a backup may bring the clip back
    /// (ADR 0010, ADR 0017). Absent for a single delete. A build that predates it reads an ordinary deletion.
    public var cleared: Bool?
    /// The stamp of the last edit the clearing device knew of (ADR 0017), so a device that never read an unpinning does
    /// not take its old pin for a newer one. Only beside `cleared`; absent from records written before it existed.
    public var clearedEdit: SyncStamp?

    public init(
        id: UUID, kind: Kind, plainHash: String? = nil, cleared: Bool? = nil, clearedEdit: SyncStamp? = nil
    ) {
        self.id = id
        self.kind = kind
        self.plainHash = plainHash
        self.cleared = cleared
        self.clearedEdit = clearedEdit
    }
}

public extension SyncStamp {
    /// A stamp that is earlier than every real one, for a row from before sync was on.
    static let origin = SyncStamp(wallMillis: 0, counter: 0, deviceID: "")
}
