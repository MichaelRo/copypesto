// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// Sealed per-GIF files in the App Group (ADR 0022), so the keyboard pastes a real GIF and plays it on its card.
public struct QuickInsertGIFStore: Sendable {
    public typealias Wanted = QuickInsertSidecar

    public static let maxGIFCount = 8
    public static let maxGIFBytes = 6 * 1024 * 1024
    public static let maxTotalBytes = 24 * 1024 * 1024
    private static let fileExtension = "pestogif"
    private static let label = "quick-insert-gif"
    private let folder: QuickInsertSidecarFolder

    public init(root: URL) {
        folder = QuickInsertSidecarFolder(
            directory: root.appendingPathComponent("quick-insert-gifs", isDirectory: true),
            fileExtension: Self.fileExtension, label: Self.label,
            maxCount: Self.maxGIFCount, maxFileBytes: Self.maxGIFBytes, maxTotalBytes: Self.maxTotalBytes
        )
    }

    public static var current: QuickInsertGIFStore? {
        AppPaths.sharedGroupDirectory.map(QuickInsertGIFStore.init(root:))
    }

    public var directory: URL {
        folder.directory
    }

    public func fileURL(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).\(Self.fileExtension)", isDirectory: false)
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

    /// A file from before revisions, until the app next writes the set.
    public func read(id: UUID, with key: SymmetricKey) throws -> Data? {
        try folder.open(fileURL(for: id), with: key, associatedData: Data("\(Self.label):\(id.uuidString)".utf8))
    }

    public func open(id: UUID, revision: String? = nil, keys: QuickInsertKeyStore) -> Data? {
        guard let key = try? keys.key() else { return nil }
        return open(id: id, revision: revision, key: key)
    }

    public func open(id: UUID, revision: String? = nil, key: SymmetricKey?) -> Data? {
        guard let key else { return nil }
        if let revision, let data = try? read(id: id, revision: revision, with: key) {
            return data
        }
        return try? read(id: id, with: key)
    }

    public func remove(id: UUID) {
        folder.remove(id: id)
    }

    public func removeAll() {
        folder.removeAll()
    }
}
