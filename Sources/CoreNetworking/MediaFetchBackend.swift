// SPDX-License-Identifier: MIT
import Foundation
import Synchronization

public protocol MediaFetchBackend: Sendable {
    func fetchLinkPreview(url: URL) async throws -> URLPreviewResult
    func downloadPicture(from url: URL, accept: String) async -> Data?
}

public enum MediaFetching {
    private static let backend = Mutex<(any MediaFetchBackend)?>(nil)

    public static var current: (any MediaFetchBackend)? {
        backend.withLock { $0 }
    }

    public static func install(_ replacement: (any MediaFetchBackend)?) {
        backend.withLock { $0 = replacement }
    }
}
