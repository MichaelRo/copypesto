// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// Sealed per-picture thumbnail files in the App Group (ADR 0022), beside the quick-insert set so the set carries
/// text and a picture's thumbnail never takes a clip's room. A file is named by the clip and the revision of the
/// picture it was made from, so a picture that did not change keeps its file and is neither decoded nor written again.
public struct QuickInsertThumbStore: Sendable {
    public static let maxTotalBytes = 4 * 1024 * 1024
    private static let directoryName = "quick-insert-thumbs"
    private static let fileExtension = "pestothumb"
    private static let sealedOverhead = 28

    /// A picture the set lists: `make` runs only when no current file exists for `revision`.
    public struct Wanted {
        public let id: UUID
        public let revision: String
        public let make: () -> Data?

        public init(id: UUID, revision: String, make: @escaping () -> Data?) {
            self.id = id
            self.revision = revision
            self.make = make
        }
    }

    public let directory: URL

    public init(root: URL) {
        directory = root.appendingPathComponent(Self.directoryName, isDirectory: true)
    }

    public static var current: QuickInsertThumbStore? {
        AppPaths.sharedGroupDirectory.map(QuickInsertThumbStore.init(root:))
    }

    public func fileURL(for id: UUID, revision: String) -> URL? {
        guard Self.isFileSafe(revision) else { return nil }
        return directory.appendingPathComponent(Self.fileName(id, revision), isDirectory: false)
    }

    /// Makes the files for `wanted`, first listed first, within `maxTotalBytes`, and removes every other file.
    public func sync(wanted: [Wanted], with key: SymmetricKey) throws {
        let fm = FileManager.default
        var seen = Set<UUID>()
        let unique = wanted.filter { Self.isFileSafe($0.revision) && seen.insert($0.id).inserted }
        guard !unique.isEmpty else { return removeAll() }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        var kept = Set<String>()
        var total = 0
        for item in unique {
            let name = Self.fileName(item.id, item.revision)
            let url = directory.appendingPathComponent(name, isDirectory: false)
            if let current = try? read(id: item.id, revision: item.revision, with: key) {
                guard total + current.count + Self.sealedOverhead <= Self.maxTotalBytes else { continue }
                total += current.count + Self.sealedOverhead
                kept.insert(name)
                continue
            }
            guard let data = item.make(), !data.isEmpty, data.count <= QuickInsertPolicy.maxThumbnailBytes,
                  total + data.count + Self.sealedOverhead <= Self.maxTotalBytes else { continue }
            let box = try AES.GCM.seal(
                data, using: key, authenticating: Self.associatedData(id: item.id, revision: item.revision)
            )
            guard let combined = box.combined else { continue }
            try combined.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            total += data.count + Self.sealedOverhead
            kept.insert(name)
        }
        for url in (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            where !kept.contains(url.lastPathComponent)
        {
            try? fm.removeItem(at: url)
        }
    }

    /// nil when there is no file for this revision; a file that will not open throws.
    public func read(id: UUID, revision: String, with key: SymmetricKey) throws -> Data? {
        guard let url = fileURL(for: id, revision: revision),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        if let size = attributes[.size] as? NSNumber,
           size.intValue > QuickInsertPolicy.maxThumbnailBytes + Self.sealedOverhead { return nil }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
        return try AES.GCM.open(box, using: key, authenticating: Self.associatedData(id: id, revision: revision))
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
        let prefix = "\(id.uuidString)."
        let fm = FileManager.default
        for url in (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            where url.lastPathComponent.hasPrefix(prefix)
        {
            try? fm.removeItem(at: url)
        }
    }

    public func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    private static func fileName(_ id: UUID, _ revision: String) -> String {
        "\(id.uuidString).\(revision).\(fileExtension)"
    }

    private static func isFileSafe(_ revision: String) -> Bool {
        !revision.isEmpty && revision.utf8.allSatisfy {
            ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x7A) || $0 == UInt8(ascii: "-")
        }
    }

    private static func associatedData(id: UUID, revision: String) -> Data {
        Data("quick-insert-thumb:\(id.uuidString):\(revision)".utf8)
    }
}
