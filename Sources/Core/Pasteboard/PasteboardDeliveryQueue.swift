// SPDX-License-Identifier: MIT
import Foundation

/// Bounded serial FIFO delivery queue for clipboard captures read by `PasteboardWatcher`.
/// Caps queued items and total queued payload bytes so a burst of rapid large copies while `StorageService.ingest`
/// is busy cannot grow memory without bound.
struct PasteboardDeliveryQueue {
    static let maxItems = 16
    static let maxBytes = 64 * 1024 * 1024

    struct Entry {
        let capture: PasteboardCapture
        let bytes: Int
        let completion: CheckedContinuation<Void, Never>?
    }

    private var entries: [Entry] = []
    private var totalBytes = 0

    var count: Int {
        entries.count
    }

    /// Returns `false` if an older queued entry had to be evicted to stay within the queue cap.
    @discardableResult
    mutating func enqueue(_ capture: PasteboardCapture, completion: CheckedContinuation<Void, Never>?) -> Bool {
        let richBytes = (capture.richPayload?.rtf?.count ?? 0)
            + (capture.richPayload?.rtfd?.count ?? 0)
            + (capture.richPayload?.html?.count ?? 0)
        let bytes = capture.payload.count + richBytes
        var evicted = false
        while entries.count >= Self.maxItems || (!entries.isEmpty && totalBytes + bytes > Self.maxBytes) {
            let dropped = entries.removeFirst()
            totalBytes = max(0, totalBytes - dropped.bytes)
            dropped.completion?.resume()
            evicted = true
        }
        entries.append(Entry(capture: capture, bytes: bytes, completion: completion))
        totalBytes += bytes
        return !evicted
    }

    mutating func dequeue() -> Entry? {
        guard !entries.isEmpty else { return nil }
        let next = entries.removeFirst()
        totalBytes = max(0, totalBytes - next.bytes)
        return next
    }

    mutating func clear() {
        let pending = entries
        entries.removeAll()
        totalBytes = 0
        for entry in pending {
            entry.completion?.resume()
        }
    }
}

#if os(macOS)
extension PasteboardWatcher {
    func enqueueDelivery(_ capture: PasteboardCapture, completion: CheckedContinuation<Void, Never>?) {
        if !deliveryQueue.enqueue(capture, completion: completion) {
            Self.logger.warning("Dropped oldest queued clipboard capture to stay within delivery queue budget")
        }
        guard activeDrainID == nil else { return }
        let drainID = UUID()
        let previous = inFlightDrain
        activeDrainID = drainID
        inFlightDrainID = drainID
        inFlightDrain = Task { await self.drainDeliveries(id: drainID, after: previous) }
    }

    func drainDeliveries(id: UUID, after previous: Task<Void, Never>?) async {
        await previous?.value
        defer {
            if activeDrainID == id { activeDrainID = nil }
            if inFlightDrainID == id {
                inFlightDrainID = nil
                inFlightDrain = nil
            }
        }
        while !Task.isCancelled, let next = deliveryQueue.dequeue() {
            if let handler = captureHandler {
                await handler(next.capture)
            }
            next.completion?.resume()
        }
    }
}
#endif
