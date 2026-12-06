// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// Sealed per-GIF sidecar files in the App Group (ADR 0061, ADR 0104): keeps `QuickInsertFile` under its 256 KB budget
/// while allowing the keyboard to paste real `UTType.gif` payloads and stream frames with minimal RAM.
public struct QuickInsertGIFStore: Sendable {
    public static let maxGIFCount = 8
    public static let maxGIFBytes = 6 * 1024 * 1024
    public static let maxTotalBytes = 24 * 1024 * 1024
    private static let directoryName = "quick-insert-gifs"
    private static let fileExtension = "pestogif"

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

    /// Writes sealed GIF sidecars up to `maxGIFCount` and `maxTotalBytes`, pruning any stale sidecars.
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

    public func open(id: UUID, keys: QuickInsertKeyStore) -> Data? {
        guard let key = try? keys.key() else { return nil }
        return try? read(id: id, with: key)
    }

    public func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func associatedData(for id: UUID) -> Data {
        Data("quick-insert-gif:\(id.uuidString)".utf8)
    }
}
