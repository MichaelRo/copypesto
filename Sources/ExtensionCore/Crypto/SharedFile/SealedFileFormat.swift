// SPDX-License-Identifier: MIT
import Foundation

/// What sets one sealed app-group file apart from another (ADR 0022, ADR 0023): its name, an eight-byte magic, a
/// version byte, the purpose string sealed in as associated data, and the most bytes a reader takes.
public struct SealedFileFormat: Equatable, Sendable {
    public let fileName: String
    public let magic: Data
    public let version: UInt8
    public let purpose: Data
    public let maxFileBytes: Int
    /// Optional prior wire version (`v1` JSON) accepted on read for seamless upgrades (ADRs 0022, 0023).
    public let legacyVersion: UInt8?
    public let legacyPurpose: Data?

    public init(
        fileName: String,
        magic: String,
        version: UInt8,
        purpose: String,
        maxFileBytes: Int,
        legacyVersion: UInt8? = nil,
        legacyPurpose: String? = nil
    ) {
        self.fileName = fileName
        self.magic = Data(magic.utf8)
        self.version = version
        self.purpose = Data(purpose.utf8)
        self.maxFileBytes = maxFileBytes
        self.legacyVersion = legacyVersion
        self.legacyPurpose = legacyPurpose.map { Data($0.utf8) }
    }

    var header: Data {
        magic + Data([version])
    }

    var legacyHeader: Data? {
        legacyVersion.map { magic + Data([$0]) }
    }

    public static let quickInsert = SealedFileFormat(
        fileName: AppIdentity.quickInsertFileName, magic: "PESTOQIS", version: 2, purpose: "pesto.quick-insert.v2",
        maxFileBytes: QuickInsertPolicy.maxFileBytes, legacyVersion: 1, legacyPurpose: "pesto.quick-insert.v1"
    )

    public static let keyboardAdditions = SealedFileFormat(
        fileName: AppIdentity.keyboardAdditionsFileName, magic: "PESTOKBA", version: 2,
        purpose: "pesto.keyboard-additions.v2", maxFileBytes: 1024 * 1024,
        legacyVersion: 1, legacyPurpose: "pesto.keyboard-additions.v1"
    )

    public static let widgetSnapshot = SealedFileFormat(
        fileName: AppIdentity.widgetSnapshotFileName, magic: "PESTOWGT", version: 2,
        purpose: "pesto.widget-snapshot.v2", maxFileBytes: WidgetSnapshotPolicy.maxFileBytes,
        legacyVersion: 1, legacyPurpose: "pesto.widget-snapshot.v1"
    )

    public static let shareCollections = SealedFileFormat(
        fileName: AppIdentity.shareCollectionsFileName, magic: "PESTOSHR", version: 2,
        purpose: "pesto.share-collections.v2", maxFileBytes: 64 * 1024,
        legacyVersion: 1, legacyPurpose: "pesto.share-collections.v1"
    )
}
