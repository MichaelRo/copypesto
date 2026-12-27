// SPDX-License-Identifier: MIT
import AppKit
import Testing
@testable import PestoCore

final class ConcurrencyProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var running = 0
    private var highest = 0

    func enter() {
        lock.withLock {
            running += 1
            highest = max(highest, running)
        }
    }

    func leave() {
        lock.withLock { running -= 1 }
    }

    var mostAtOnce: Int {
        lock.withLock { highest }
    }
}

@Suite("PasteboardWatcher ticks do not overlap")
struct PasteboardWatcherOverlapTests {
    private func write(_ text: String, to board: FakePasteboard) {
        board.write(types: [.string], data: [.string: Data(text.utf8)], strings: [.string: text])
    }

    @Test("a tick that fires while the previous copy is still being handled waits for a later tick")
    func whenTheHandlerIsSlow_thenCopiesAreHandledOneAtATimeAndInOrder() async {
        let board = FakePasteboard()
        let watcher = PasteboardWatcher(pasteboard: board, frontmostProvider: FakeFrontmost(bundleID: "com.example.x"))
        let probe = ConcurrencyProbe()
        let handled = CaptureCollector()
        await watcher.onCapture { capture in
            probe.enter()
            try? await Task.sleep(for: .milliseconds(150))
            handled.append(capture)
            probe.leave()
        }

        write("first", to: board)
        async let firstTick: Void = watcher.tick()
        try? await Task.sleep(for: .milliseconds(40))
        write("second", to: board)
        async let secondTick: Void = watcher.tick()
        _ = await (firstTick, secondTick)
        await watcher.tick()

        #expect(probe.mostAtOnce == 1, "two copies were being handled at once")
        #expect(handled.all.compactMap(\.payloadString) == ["first", "second"])
    }

    @Test("rapid back-to-back copies during a slow handler are queued in FIFO order without dropping any")
    func whenRapidCopiesArriveDuringSlowHandler_thenNoneAreDropped() async {
        let board = FakePasteboard()
        let watcher = PasteboardWatcher(pasteboard: board, frontmostProvider: FakeFrontmost(bundleID: "com.example.x"))
        let probe = ConcurrencyProbe()
        let handled = CaptureCollector()
        await watcher.onCapture { capture in
            probe.enter()
            try? await Task.sleep(for: .milliseconds(80))
            handled.append(capture)
            probe.leave()
        }

        await watcher.start(period: .milliseconds(15))
        write("one", to: board)
        await waitUntil(timeout: 2.0) { await watcher.ticksStarted >= 1 }
        write("two", to: board)
        await waitUntil(timeout: 2.0) { await watcher.ticksStarted >= 2 }
        write("three", to: board)

        await waitUntil(timeout: 3.0) { handled.all.count >= 3 }
        await watcher.stop()

        #expect(probe.mostAtOnce == 1)
        #expect(handled.all.compactMap(\.payloadString) == ["one", "two", "three"])
    }

    @Test("stop and restart while a handler is still in flight preserves serial FIFO delivery")
    func whenStoppedAndRestartedDuringSlowHandler_thenNeverOverlaps() async {
        let board = FakePasteboard()
        let watcher = PasteboardWatcher(pasteboard: board, frontmostProvider: FakeFrontmost(bundleID: "com.example.x"))
        let probe = ConcurrencyProbe()
        let handled = CaptureCollector()
        await watcher.onCapture { capture in
            probe.enter()
            try? await Task.sleep(for: .milliseconds(120))
            handled.append(capture)
            probe.leave()
        }

        await watcher.start(period: .milliseconds(15))
        write("first", to: board)
        await waitUntil(timeout: 2.0) { probe.mostAtOnce >= 1 }
        await watcher.stop()

        // Restart immediately while "first" is still inside its 120 ms handler.
        await watcher.start(period: .milliseconds(15))
        write("second", to: board)
        await waitUntil(timeout: 3.0) { handled.all.contains { $0.payloadString == "second" } }
        await watcher.stop()

        #expect(probe.mostAtOnce == 1, "restart overlapped an in-flight delivery")
        #expect(handled.all.contains { $0.payloadString == "second" }, "post-restart capture was dropped")
    }

    @Test("PasteboardDeliveryQueue caps both item count and total queued bytes")
    func whenQueueExceedsCaps_thenOldestEntriesEvicted() {
        var queue = PasteboardDeliveryQueue()
        for idx in 0..<20 {
            let text = "clip-\(idx)"
            let capture = PasteboardCapture(
                typeIdentifier: "public.utf8-plain-text", payload: Data(text.utf8),
                payloadString: text, contentHash: text
            )
            queue.enqueue(capture, completion: nil)
        }
        #expect(queue.count == PasteboardDeliveryQueue.maxItems)
        #expect(queue.dequeue()?.capture.payloadString == "clip-4")

        var byteQueue = PasteboardDeliveryQueue()
        let big = Data(repeating: 0xAB, count: 40 * 1024 * 1024)
        byteQueue.enqueue(
            PasteboardCapture(typeIdentifier: "public.png", payload: big, contentHash: "big1"), completion: nil
        )
        let keptAll = byteQueue.enqueue(
            PasteboardCapture(typeIdentifier: "public.png", payload: big, contentHash: "big2"), completion: nil
        )
        #expect(!keptAll)
        #expect(byteQueue.count == 1)
        #expect(byteQueue.dequeue()?.capture.contentHash == "big2")
    }

    private func waitUntil(timeout: TimeInterval, condition: () async -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while await !condition(), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}
