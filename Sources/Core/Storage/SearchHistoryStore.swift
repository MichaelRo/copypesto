// SPDX-License-Identifier: MIT
import Foundation

/// Persists recent search queries encrypted at rest under the install history key (`SealedFile`, ADR 0002),
/// rather than in plaintext preferences. Any legacy plaintext preference is deleted on first read without copying.
public final class SearchHistoryStore: Sendable {
    public static let fileName = "search-history.sealed"
    public static let didChangeNotification = Notification.Name("net.copypesto.pesto.searchHistoryDidChange")
    public static let shared = SearchHistoryStore()

    private let file: SealedFile
    private let removeLegacyPlaintext: @Sendable () -> Void

    public init(
        fileURL: URL = AppPaths.supportDirectory.appendingPathComponent(SearchHistoryStore.fileName),
        encryption: BlobEncryption = BlobEncryption(),
        removeLegacyPlaintext: @escaping @Sendable () -> Void = {
            if AppDefaults.store.object(forKey: SearchHistory.defaultsKey) != nil {
                AppDefaults.store.removeObject(forKey: SearchHistory.defaultsKey)
            }
        }
    ) {
        file = SealedFile(url: fileURL, encryption: encryption)
        self.removeLegacyPlaintext = removeLegacyPlaintext
    }

    public func load() -> [String] {
        removeLegacyPlaintext()
        guard let data = file.read(),
              let decoded = try? JSONDecoder().decode([String].self, from: data) else
        {
            return []
        }
        return decoded
    }

    @discardableResult
    public func record(_ query: String) -> [String] {
        removeLegacyPlaintext()
        let currentRaw = load().joined(separator: SearchHistory.separator)
        let updatedRaw = SearchHistory.recording(query, in: currentRaw)
        let updated = SearchHistory.entries(from: updatedRaw)
        guard updated != SearchHistory.entries(from: currentRaw) else { return updated }
        if let data = try? JSONEncoder().encode(updated) {
            try? file.write(data)
            NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
        }
        return updated
    }

    public func clear() {
        removeLegacyPlaintext()
        file.remove()
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }
}
