// SPDX-License-Identifier: MIT
import Foundation

public enum StorageFootprint {
    /// What the files in `folder` take on disk: the database, its log, large clips, previews and caches. Links are
    /// counted as links and not followed.
    public static func allocatedBytes(in folder: URL) -> Int {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys)) else {
            return 0
        }
        var total = 0
        for case let file as URL in files {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            total += values.totalFileAllocatedSize ?? 0
        }
        return total
    }
}
