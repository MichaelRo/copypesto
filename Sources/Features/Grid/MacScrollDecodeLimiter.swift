// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// Bounds concurrent off-main thumbnail decodes on macOS during rapid shelf scrolling so fast swipes never flood
/// `ThumbnailService` with queued decodes for already-passed cards (P1-2). `ThumbnailCache` hits bypass this gate.
actor MacScrollDecodeLimiter {
    static let shared = MacScrollDecodeLimiter()

    private var scrollingHosts: Set<GridHost> = []
    private var latestSequenceByHost: [GridHost: UInt64] = [:]
    private var inFlight = 0
    private var waiters: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []

    private var isScrolling: Bool {
        !scrollingHosts.isEmpty
    }

    private var limit: Int {
        isScrolling ? 2 : 4
    }

    /// Updates scrolling state per host, ignoring out-of-order unstructured `Task` deliveries via monotonic `seq`.
    func setScrolling(_ scrolling: Bool, for host: GridHost = .shelf, seq: UInt64? = nil) {
        if let seq {
            if let last = latestSequenceByHost[host], seq < last { return }
            latestSequenceByHost[host] = seq
        }
        let wasScrolling = isScrolling
        if scrolling {
            scrollingHosts.insert(host)
        } else {
            scrollingHosts.remove(host)
        }
        guard wasScrolling != isScrolling else { return }
        drainWaiters()
    }

    func acquire() async -> Bool {
        guard !Task.isCancelled else { return false }
        if inFlight < limit {
            inFlight += 1
            return true
        }
        let waiterID = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                    return
                }
                if inFlight < limit {
                    inFlight += 1
                    continuation.resume(returning: true)
                    return
                }
                waiters.append((waiterID, continuation))
            }
        } onCancel: {
            Task { await self.cancelWaiter(waiterID) }
        }
    }

    func release() {
        inFlight = max(0, inFlight - 1)
        drainWaiters()
    }

    private func cancelWaiter(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        let entry = waiters.remove(at: index)
        entry.continuation.resume(returning: false)
    }

    private func drainWaiters() {
        while inFlight < limit, !waiters.isEmpty {
            let next = waiters.removeFirst()
            inFlight += 1
            next.continuation.resume(returning: true)
        }
    }
}
