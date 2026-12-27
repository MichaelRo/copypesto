// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// Sealed per-picture thumbnail files in the App Group (ADR 0022), beside the quick-insert set so the set carries
/// text and a picture's thumbnail never takes a clip's room.
public struct QuickInsertThumbStore: Sendable {
    public typealias Wanted = QuickInsertSidecar

    public static let maxTotalBytes = 4 * 1024 * 1024
    private let folder: QuickInsertSidecarFolder

    public init(root: URL) {
        folder = QuickInsertSidecarFolder(
            directory: root.appendingPathComponent("quick-insert-thumbs", isDirectory: true),
            fileExtension: "pestothumb", label: "quick-insert-thumb",
            maxFileBytes: QuickInsertPolicy.maxThumbnailBytes, maxTotalBytes: Self.maxTotalBytes
        )
    }

    public static var current: QuickInsertThumbStore? {
        AppPaths.sharedGroupDirectory.map(QuickInsertThumbStore.init(root:))
    }

    public var directory: URL {
        folder.directory
    }

    public func fileURL(for id: UUID, revision: String) -> URL? {
        folder.fileURL(for: id, revision: revision)
    }

    public func sync(wanted: [Wanted], with key: SymmetricKey) throws {
        try folder.sync(wanted: wanted, with: key)
    }

    public func read(id: UUID, revision: String, with key: SymmetricKey) throws -> Data? {
        try folder.read(id: id, revision: revision, with: key)
    }

    public func open(id: UUID, revision: String, keys: QuickInsertKeyStore) -> Data? {
        guard let key = try? keys.key() else { return nil }
        return try? read(id: id, revision: revision, with: key)
    }

    /// What a card draws for `entry`: its sidecar, else the thumbnail a set from before ADR 0022 or the keyboard's
    /// additions carry inline.
    public func thumbnail(for entry: QuickInsertEntry, keys: QuickInsertKeyStore) -> Data? {
        thumbnail(for: entry, key: try? keys.key())
    }

    /// As `thumbnail(for:keys:)`, with the key the set was opened with, so a row of cards asks the Keychain once.
    public func thumbnail(for entry: QuickInsertEntry, key: SymmetricKey?) -> Data? {
        if let revision = entry.thumbnailRevision, let key,
           let data = try? read(id: entry.id, revision: revision, with: key)
        {
            return data
        }
        return entry.thumbnail
    }

    public func remove(id: UUID) {
        folder.remove(id: id)
    }

    public func removeAll() {
        folder.removeAll()
    }
}
