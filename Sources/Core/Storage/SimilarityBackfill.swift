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
    private var unwindingTask: Task<Void, Never>?
    private var stopTask: Task<Void, Never>?
    private var runGeneration: UInt64 = 0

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

    public func start(
        service: StorageService,
        forceReload: Bool = false,
        isPaused: @escaping @MainActor () -> Bool
    ) {
        runGeneration &+= 1
        let generation = runGeneration
        let previous = task ?? unwindingTask
        previous?.cancel()
        unwindingTask = nil
        let pendingStop = stopTask
        let batchSize = batchSize
        let stepDelay = stepDelay
        let pauseDelay = pauseDelay
        task = Task(priority: .background) { [weak self] in
            defer {
                if self?.runGeneration == generation {
                    self?.task = nil
                }
            }
            await previous?.value
            await pendingStop?.value
            guard !Task.isCancelled, self?.runGeneration == generation else { return }
            do {
                try await StorageWork.offMain(priority: .background) {
                    try await service.loadSimilarityIndex(force: forceReload)
                }
                var cursor: Date?
                var excluding: Set<UUID> = []
                while !Task.isCancelled {
                    if isPaused() {
                        try await Task.sleep(for: pauseDelay)
                        continue
                    }
                    let currentCursor = cursor
                    let currentExcluding = excluding
                    let pass = try await StorageWork.offMain(priority: .background) {
                        try await service.signMissingClips(
                            limit: batchSize, before: currentCursor, excluding: currentExcluding
                        )
                    }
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

    /// Pauses background signing without discarding the warm in-memory index (used across normal app backgrounding
    /// so warm foreground resume avoids reloading all clips from SQLite). Retains the unwinding handle so a subsequent
    /// `stop(service:)` awaits full cancellation before dropping the index.
    public func pause() {
        runGeneration &+= 1
        if let active = task {
            active.cancel()
            unwindingTask = active
            task = nil
        }
    }

    /// Cancels backfill and drops the in-memory index so locked or wiped history leaves no signatures in RAM.
    public func stop(service: StorageService?) {
        runGeneration &+= 1
        let generation = runGeneration
        let previous = task ?? unwindingTask
        previous?.cancel()
        task = nil
        unwindingTask = nil
        guard let service else { return }
        let priorStop = stopTask
        stopTask = Task(priority: .utility) { [weak self] in
            await priorStop?.value
            await previous?.value
            guard self?.runGeneration == generation else { return }
            await StorageWork.offMain(priority: .utility) {
                await service.dropSimilarityIndex()
            }
            if self?.runGeneration == generation {
                self?.stopTask = nil
            }
        }
    }

    public func waitUntilIdle() async {
        await task?.value
        await unwindingTask?.value
        await stopTask?.value
    }
}
