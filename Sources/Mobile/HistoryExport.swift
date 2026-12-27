// SPDX-License-Identifier: MIT
import SwiftUI

/// The history export Settings started. Settings holds it, not the row that starts it: a row is thrown away when it
/// scrolls out of sight, and the export or the file being shared went with it.
@MainActor
@Observable
final class HistoryExport {
    var share: ClipShare?
    private(set) var isRunning = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var file: URL?

    func start(_ write: @escaping @MainActor () async -> URL?) {
        guard !isRunning, share == nil else { return }
        isRunning = true
        task = Task {
            defer { isRunning = false }
            guard let url = await write() else { return }
            guard !Task.isCancelled else { return ShareFile.remove(url) }
            file = url
            share = ClipShare(file: url, title: "pesto-history.json")
        }
    }

    /// The share sheet closed: the readable copy goes.
    func finish() {
        file.map(ShareFile.remove)
        file = nil
    }

    func cancel() {
        task?.cancel()
        share = nil
        finish()
    }
}
