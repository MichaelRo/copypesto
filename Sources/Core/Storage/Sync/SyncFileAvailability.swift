// SPDX-License-Identifier: MIT
import Foundation

enum SyncFileAvailability {
    static let datalessFlag = DatalessFile.flag

    /// False for a file a provider has listed but not downloaded yet; asking for it to be downloaded starts that, off
    /// this thread. A file in an ordinary folder is always readable.
    static func isReadable(
        _ url: URL,
        flags: (URL) -> UInt32? = DatalessFile.fileFlags,
        ubiquitousStatus: (URL) -> CloudPlaceholder.UbiquitousStatus? = CloudPlaceholder.defaultUbiquitousStatus,
        startUbiquitousDownload: (URL) -> Void = CloudPlaceholder.startUbiquitousDownload
    )
        -> Bool
    {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        return !CloudPlaceholder.requestsDownload(
            of: url, flags: flags, ubiquitousStatus: ubiquitousStatus, startUbiquitousDownload: startUbiquitousDownload
        )
    }
}
