// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// Bridges `@MainActor` callers onto Swift's concurrent executor before invoking long `@ModelActor` storage work.
///
/// SwiftData's `DefaultSerialModelExecutor` runs a `@ModelActor` method on the calling thread until its first
/// suspension. Calling a long `StorageService` method directly from `@MainActor` therefore blocks the main thread even
/// when the service itself was constructed off main. Wrapping the call in `StorageWork.offMain` hops onto the
/// concurrent executor first so the entire SwiftData/crypto stretch executes off the main thread.
public enum StorageWork {
    /// Runs throwing `work` in a detached task on the global concurrent executor, off the main thread, while
    /// propagating structured cancellation from the caller.
    public static func offMain<T: Sendable>(
        priority: TaskPriority? = nil,
        _ work: @escaping @Sendable () async throws -> T
    ) async throws
    -> T {
        let task = Task.detached(priority: priority) {
            try await work()
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Runs non-throwing `work` in a detached task on the global concurrent executor, off the main thread, while
    /// propagating structured cancellation from the caller.
    public static func offMain<T: Sendable>(
        priority: TaskPriority? = nil,
        _ work: @escaping @Sendable () async -> T
    ) async
    -> T {
        let task = Task.detached(priority: priority) {
            await work()
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Ranks clips by semantic similarity to `queryEmbedding` off the main thread in pages of `pageSize` rows, keeping
    /// only matching clip IDs and scores in memory across pages.
    @concurrent
    public static func rankSemantic(
        queryEmbedding: Data,
        in container: ModelContainer,
        pageSize: Int = 50
    ) async
    -> [UUID] {
        let idContext = ModelContext(container)
        let withVector = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.embeddingCiphertext != nil || $0.legacyEmbeddingData != nil }
        )
        guard let ids = try? idContext.fetchIdentifiers(withVector) else { return [] }
        var scored: [(UUID, Float)] = []
        for start in stride(from: 0, to: ids.count, by: pageSize) {
            if Task.isCancelled { return [] }
            let page = Array(ids[start..<min(start + pageSize, ids.count)])
            let pageContext = ModelContext(container)
            let items = (try? pageContext.fetch(FetchDescriptor<ClipboardItem>(
                predicate: #Predicate { page.contains($0.persistentModelID) }
            ))) ?? []
            for item in items {
                guard let data = item.embeddingData else { continue }
                let similarity = SemanticIndexer.cosineSimilarity(queryEmbedding, data)
                if similarity >= SemanticSearch.threshold {
                    scored.append((item.id, similarity))
                }
            }
            await Task.yield()
        }
        return scored.sorted { $0.1 > $1.1 }.map(\.0)
    }
}

public extension StorageService {
    /// Whether this actor turn is executing on the main thread (used by threading tests).
    func isRunningOnMainThread() -> Bool {
        Thread.isMainThread
    }
}
