// SPDX-License-Identifier: MIT
import Foundation

/// A file a provider has listed in the sync folder but not downloaded: reading it would wait for the network.
enum CloudPlaceholder {
    struct UbiquitousStatus {
        let isUbiquitousItem: Bool
        let downloadingStatus: URLUbiquitousItemDownloadingStatus?
    }

    static func defaultUbiquitousStatus(_ url: URL) -> UbiquitousStatus? {
        guard let values = try? url.resourceValues(forKeys: [
            .isUbiquitousItemKey,
            .ubiquitousItemDownloadingStatusKey
        ]) else { return nil }
        return UbiquitousStatus(
            isUbiquitousItem: values.isUbiquitousItem == true,
            downloadingStatus: values.ubiquitousItemDownloadingStatus
        )
    }

    static func startUbiquitousDownload(_ url: URL) {
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
    }

    /// True for a file whose bytes are not here; its download is started off this thread.
    static func requestsDownload(
        of url: URL,
        flags: (URL) -> UInt32?,
        ubiquitousStatus: (URL) -> UbiquitousStatus?,
        startUbiquitousDownload: (URL) -> Void
    )
        -> Bool
    {
        if DatalessFile.isDataless(url, flags: flags) {
            DatalessFile.fetchInBackground(url)
            return true
        }
        guard let values = ubiquitousStatus(url), values.isUbiquitousItem,
              values.downloadingStatus != .current, values.downloadingStatus != .downloaded else { return false }
        startUbiquitousDownload(url)
        return true
    }
}
