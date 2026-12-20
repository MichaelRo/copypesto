// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// Sealed per-GIF sidecar files in the App Group (ADR 0022): keeps `QuickInsertFile` under its 256 KB budget
/// while allowing the keyboard to paste real `UTType.gif` payloads and stream frames with minimal RAM.
public struct QuickInsertGIFStore: Sendable {
    public static let maxGIFCount = 8
    public static let maxGIFBytes = 6 * 1024 * 1024
    public static let maxTotalBytes = 24 * 1024 * 1024
    private static let directoryName = "quick-insert-gifs"
    private static let fileExtension = "pestogif"
    private static let sealedOverhead = 28

    /// An animated GIF the set lists: `make` runs only when no current file exists for `revision`.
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

    public static var current: QuickInsertGIFStore? {
        AppPaths.sharedGroupDirectory.map(QuickInsertGIFStore.init(root:))
    }

    public func fileURL(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).\(Self.fileExtension)", isDirectory: false)
    }

    public func fileURL(for id: UUID, revision: String) -> URL? {
        guard Self.isFileSafe(revision) else { return nil }
        return directory.appendingPathComponent(Self.fileName(id, revision), isDirectory: false)
    }

    /// Writes sealed revisioned GIF sidecars up to `maxGIFCount` and `maxTotalBytes`, reusing unchanged files without
    /// calling `make`, and pruning any stale or legacy sidecars.
    public func sync(wanted: [Wanted], with key: SymmetricKey) throws {
        let fm = FileManager.default
        var seen = Set<UUID>()
        let unique = wanted.filter { Self.isFileSafe($0.revision) && seen.insert($0.id).inserted }
        guard !unique.isEmpty else { return removeAll() }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        var kept = Set<String>()
        var count = 0
        var total = 0
        for item in unique {
            guard count < Self.maxGIFCount else { break }
            let name = Self.fileName(item.id, item.revision)
            let url = directory.appendingPathComponent(name, isDirectory: false)
            if let existingSize = existingVerifiedByteCount(id: item.id, revision: item.revision, with: key) {
                guard existingSize <= Self.maxGIFBytes, total + existingSize <= Self.maxTotalBytes else { continue }
                count += 1
                total += existingSize
                kept.insert(name)
                continue
            }
            guard let data = item.make(), !data.isEmpty,
                  data.count <= Self.maxGIFBytes,
                  total + data.count <= Self.maxTotalBytes else { continue }
            let box = try AES.GCM.seal(
                data, using: key, authenticating: Self.associatedData(for: item.id, revision: item.revision)
            )
            guard let combined = box.combined else { continue }
            try combined.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            count += 1
            total += data.count
            kept.insert(name)
        }
        guard !kept.isEmpty else { return removeAll() }
        for url in (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            where !kept.contains(url.lastPathComponent)
        {
            try? fm.removeItem(at: url)
        }
    }

    /// Writes sealed legacy-named GIF sidecars up to `maxGIFCount` and `maxTotalBytes`, pruning any stale sidecars.
    public func sync(blobs: [(id: UUID, data: Data)], with key: SymmetricKey) throws {
        let fm = FileManager.default
        var kept: [(id: UUID, data: Data)] = []
        var total = 0
        for (id, data) in blobs {
            guard kept.count < Self.maxGIFCount,
                  data.count <= Self.maxGIFBytes,
                  total + data.count <= Self.maxTotalBytes else { continue }
            kept.append((id, data))
            total += data.count
        }
        guard !kept.isEmpty else {
            removeAll()
            return
        }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let keptNames = Set(kept.map { "\($0.id.uuidString).\(Self.fileExtension)" })
        if let existing = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            for url in existing where !keptNames.contains(url.lastPathComponent) {
                try? fm.removeItem(at: url)
            }
        }
        for (id, data) in kept {
            let url = fileURL(for: id)
            let box = try AES.GCM.seal(data, using: key, authenticating: associatedData(for: id))
            guard let combined = box.combined else { continue }
            try combined.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    public func read(id: UUID, revision: String, with key: SymmetricKey) throws -> Data? {
        guard let url = fileURL(for: id, revision: revision),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        if let size = attributes[.size] as? NSNumber, size.intValue > Self.maxGIFBytes + 1024 {
            return nil
        }
        let combined = try Data(contentsOf: url)
        let box = try AES.GCM.SealedBox(combined: combined)
        return try AES.GCM.open(box, using: key, authenticating: Self.associatedData(for: id, revision: revision))
    }

    public func read(id: UUID, with key: SymmetricKey) throws -> Data? {
        let url = fileURL(for: id)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        if let size = attributes[.size] as? NSNumber, size.intValue > Self.maxGIFBytes + 1024 {
            return nil
        }
        let combined = try Data(contentsOf: url)
        let box = try AES.GCM.SealedBox(combined: combined)
        return try AES.GCM.open(box, using: key, authenticating: associatedData(for: id))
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

    private func existingVerifiedByteCount(id: UUID, revision: String, with key: SymmetricKey) -> Int? {
        guard let data = try? read(id: id, revision: revision, with: key) else { return nil }
        return data.count
    }

    private static func fileName(_ id: UUID, _ revision: String) -> String {
        "\(id.uuidString).\(revision).\(fileExtension)"
    }

    private static func isFileSafe(_ revision: String) -> Bool {
        !revision.isEmpty && revision.utf8.allSatisfy {
            ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x7A) || $0 == UInt8(ascii: "-")
        }
    }

    private func associatedData(for id: UUID) -> Data {
        Data("quick-insert-gif:\(id.uuidString)".utf8)
    }

    private static func associatedData(for id: UUID, revision: String) -> Data {
        Data("quick-insert-gif:\(id.uuidString):\(revision)".utf8)
    }
}
