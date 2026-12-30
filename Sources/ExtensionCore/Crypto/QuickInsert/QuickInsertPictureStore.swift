// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// The pictures the keyboard copies at full size (ADR 0022): a JPEG or PNG without its metadata, sealed beside the
/// set. A picture with no file here is copied as its thumbnail, and the keyboard says so.
public struct QuickInsertPictureStore: Sendable {
    public typealias Wanted = QuickInsertSidecar

    public static let maxPictures = 24
    /// Of `maxPictures`, how many pinned ones come before the newest.
    static let maxPinned = 12
    public static let maxPictureBytes = 3 * 1024 * 1024
    public static let maxTotalBytes = 24 * 1024 * 1024
    private let folder: QuickInsertSidecarFolder

    public init(root: URL) {
        folder = QuickInsertSidecarFolder(
            directory: root.appendingPathComponent("quick-insert-pictures", isDirectory: true),
            fileExtension: "pestopicture", label: "quick-insert-picture",
            maxCount: Self.maxPictures, maxFileBytes: Self.maxPictureBytes, maxTotalBytes: Self.maxTotalBytes
        )
    }

    public static var current: QuickInsertPictureStore? {
        AppPaths.sharedGroupDirectory.map(QuickInsertPictureStore.init(root:))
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

    /// The still pictures of `set` to keep at full size: a few pinned ones, then the newest.
    public static func listed(in set: QuickInsertSet) -> [QuickInsertEntry] {
        var seen = Set<UUID>()
        let stills = set.entries
            .filter { $0.kind == .image && !$0.isAnimated && $0.thumbnailRevision != nil }
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.date > $1.date }
        let pinned = stills.filter { $0.section == .pinned }.prefix(maxPinned)
        let first = Set(pinned.map(\.id))
        return Array((pinned + stills.filter { !first.contains($0.id) }).prefix(maxPictures))
    }

    /// Removes the pictures `set` no longer lists, without making any.
    public func keepOnly(_ set: QuickInsertSet) {
        folder.keepOnly(Self.listed(in: set).compactMap { entry in
            entry.thumbnailRevision.map { (entry.id, $0) }
        })
    }

    public func read(id: UUID, revision: String, with key: SymmetricKey) throws -> Data? {
        try folder.read(id: id, revision: revision, with: key)
    }

    public func picture(for entry: QuickInsertEntry, key: SymmetricKey?) -> Data? {
        guard let key, let revision = entry.thumbnailRevision else { return nil }
        return try? read(id: entry.id, revision: revision, with: key)
    }

    public func remove(id: UUID) {
        folder.remove(id: id)
    }

    public func removeAll() {
        folder.removeAll()
    }
}
