// SPDX-License-Identifier: MIT
import Foundation
import os

/// Loads the in-memory `SimilarityIndex` and backfills signatures for unsigned clips in small idle batches, pausing
/// while the history is locked or Low Power Mode is on (ADR 0016). Shared by macOS and iOS.
@MainActor
public final class SimilarityBackfill {
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "Similarity")

    private let batchSize: Int
    private let stepDelay: Duration
    private let pauseDelay: Duration
    private var task: Task<Void, Never>?

    public var isRunning: Bool {
        task != nil
    }

    public init(
        batchSize: Int = 10,
        stepDelay: Duration = .milliseconds(250),
        pauseDelay: Duration = .seconds(30)
    ) {
        self.batchSize = batchSize
        self.stepDelay = stepDelay
        self.pauseDelay = pauseDelay
    }

    public func start(service: StorageService, isPaused: @escaping @MainActor () -> Bool) {
        task?.cancel()
        let batchSize = batchSize
        let stepDelay = stepDelay
        let pauseDelay = pauseDelay
        task = Task(priority: .background) { [weak self] in
            defer { self?.task = nil }
            do {
                try await service.loadSimilarityIndex()
                var cursor: Date?
                var excluding: Set<UUID> = []
                while !Task.isCancelled {
                    if isPaused() {
                        try await Task.sleep(for: pauseDelay)
                        continue
                    }
                    let pass = try await service.signMissingClips(
                        limit: batchSize, before: cursor, excluding: excluding
                    )
                    if pass.isFinished { return }
                    cursor = pass.nextCursor
                    excluding = pass.skippingIDs
                    if stepDelay > .zero {
                        try await Task.sleep(for: stepDelay)
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                Self.logger.error("similarity work stopped: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Cancels backfill and drops the in-memory index so locked or wiped history leaves no signatures in RAM.
    public func stop(service: StorageService?) {
        task?.cancel()
        task = nil
        guard let service else { return }
        Task { await service.dropSimilarityIndex() }
    }

    public func waitUntilIdle() async {
        await task?.value
    }
}
