// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// A picture the quick-insert set lists: `make` runs only when no current file exists for `revision`.
public struct QuickInsertSidecar {
    public let id: UUID
    public let revision: String
    public let make: () -> Data?

    public init(id: UUID, revision: String, make: @escaping () -> Data?) {
        self.id = id
        self.revision = revision
        self.make = make
    }
}

/// Sealed files in the App Group beside the quick-insert set (ADR 0022), one per clip, each named by the revision of
/// the picture it was made from, so an unchanged picture is neither decoded nor written again.
struct QuickInsertSidecarFolder {
    let directory: URL
    let fileExtension: String
    /// Leads the associated data, so a file moved from another kind of sidecar does not open.
    let label: String
    var maxCount = Int.max
    let maxFileBytes: Int
    let maxTotalBytes: Int

    private static let sealedOverhead = 28

    func fileURL(for id: UUID, revision: String) -> URL? {
        guard Self.isFileSafe(revision) else { return nil }
        return directory.appendingPathComponent(fileName(id, revision), isDirectory: false)
    }

    /// Makes the files for `wanted`, first listed first, within the limits, and removes every other file. A cancelled
    /// task stops between two files and removes nothing: whoever cancelled it cleans up or writes again.
    func sync(wanted: [QuickInsertSidecar], with key: SymmetricKey) throws {
        var seen = Set<UUID>()
        let unique = wanted.filter { Self.isFileSafe($0.revision) && seen.insert($0.id).inserted }
        guard !unique.isEmpty else { return removeAll() }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var kept = Set<String>()
        var total = 0
        for item in unique {
            guard !Task.isCancelled else { return }
            guard kept.count < maxCount else { break }
            let size = try autoreleasepool { try write(item, room: maxTotalBytes - total, with: key) }
            guard let size else { continue }
            total += size
            kept.insert(fileName(item.id, item.revision))
        }
        guard !kept.isEmpty else { return removeAll() }
        removeFiles { !kept.contains($0) }
    }

    /// nil when there is no file for this revision; a file that will not open throws.
    func read(id: UUID, revision: String, with key: SymmetricKey) throws -> Data? {
        guard let url = fileURL(for: id, revision: revision) else { return nil }
        return try open(url, with: key, associatedData: associatedData(id, revision))
    }

    func open(_ url: URL, with key: SymmetricKey, associatedData: Data) throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        if let size = attributes[.size] as? NSNumber, size.intValue > maxFileBytes + Self.sealedOverhead { return nil }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
        return try AES.GCM.open(box, using: key, authenticating: associatedData)
    }

    func remove(id: UUID) {
        removeFiles { $0.hasPrefix("\(id.uuidString).") }
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// The bytes the clip's file takes, nil when it has none: the picture could not be made, or there is no room.
    private func write(_ item: QuickInsertSidecar, room: Int, with key: SymmetricKey) throws -> Int? {
        if let current = try? read(id: item.id, revision: item.revision, with: key) {
            return current.count <= room ? current.count : nil
        }
        guard let url = fileURL(for: item.id, revision: item.revision), let data = item.make(), !data.isEmpty,
              data.count <= min(maxFileBytes, room), !Task.isCancelled else { return nil }
        let box = try AES.GCM.seal(data, using: key, authenticating: associatedData(item.id, item.revision))
        guard let combined = box.combined else { return nil }
        try combined.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return data.count
    }

    private func removeFiles(where isStale: (String) -> Bool) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for url in files where isStale(url.lastPathComponent) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func fileName(_ id: UUID, _ revision: String) -> String {
        "\(id.uuidString).\(revision).\(fileExtension)"
    }

    private func associatedData(_ id: UUID, _ revision: String) -> Data {
        Data("\(label):\(id.uuidString):\(revision)".utf8)
    }

    private static func isFileSafe(_ revision: String) -> Bool {
        !revision.isEmpty && revision.utf8.allSatisfy {
            ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x7A) || $0 == UInt8(ascii: "-")
        }
    }
}
