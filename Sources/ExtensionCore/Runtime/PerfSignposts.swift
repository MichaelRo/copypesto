// SPDX-License-Identifier: MIT
import Foundation
import os
import Synchronization

/// Signpost intervals on the copy, paste and shelf paths. They cost nothing while Instruments is not recording.
/// A latency-bench launch (`PESTO_UITEST_REAL_PASTE`) also writes each interval to `perf-timeline.tsv` in the working
/// folder on the system uptime clock, so `scripts/bench-latency.sh` can line the stages up with the key press and the
/// moment the target app received the clip without a profiler.
public enum PerfSignposts {
    public static let copy = PerfChannel(category: "Copy")
    public static let paste = PerfChannel(category: "Paste")
    public static let shelf = PerfChannel(category: "Shelf")
    /// The keyboard's Ask (ADR 0022): how long a question takes to become filters. Its name is all it carries.
    public static let ask = PerfChannel(category: "Ask")
    /// Real `PestoKeyboard.appex` lifecycle and open stages (ADR 0022).
    public static let keyboard = PerfChannel(category: "Keyboard")
}

public struct PerfChannel: Sendable {
    fileprivate let signposter: OSSignposter
    fileprivate let category: String

    init(category: String) {
        signposter = OSSignposter(subsystem: AppIdentity.logSubsystem, category: category)
        self.category = category
    }

    public func begin(_ name: StaticString) -> PerfInterval {
        PerfInterval(
            channel: self, name: name,
            state: signposter.beginInterval(name, id: signposter.makeSignpostID()),
            startNanos: PerfTimeline.isRecording ? PerfTimeline.now() : 0
        )
    }

    public func event(_ name: StaticString, _ detail: String) {
        signposter.emitEvent(name, "\(detail, privacy: .private)")
        if PerfTimeline.isRecording {
            let now = PerfTimeline.now()
            PerfTimeline.record(channel: category, name: "\(name)(\(detail))", start: now, end: now)
        }
    }
}

public struct PerfInterval: Sendable {
    fileprivate let channel: PerfChannel
    fileprivate let name: StaticString
    fileprivate let state: OSSignpostIntervalState
    fileprivate let startNanos: UInt64

    public func end() {
        channel.signposter.endInterval(name, state)
        if PerfTimeline.isRecording {
            PerfTimeline.record(channel: channel.category, name: "\(name)", start: startNanos, end: PerfTimeline.now())
        }
    }

    /// Ends once the main run loop has finished the pass it is in, after Core Animation's commit (observer order
    /// 2,000,000): the nearest thing to "the first frame was submitted" that needs no private API.
    @MainActor
    public func endAfterNextCommit() {
        let interval = self
        let observer = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault, CFRunLoopActivity.beforeWaiting.rawValue, false, 2_100_000
        ) { _, _ in interval.end() }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }
}

/// Back-to-back stages of one operation: starting the next ends the previous one, and `finish()` ends the last, so an
/// early return leaves no interval open.
public final class PerfStages: Sendable {
    private let channel: PerfChannel
    private let current = Mutex<PerfInterval?>(nil)

    public init(_ channel: PerfChannel, first: StaticString) {
        self.channel = channel
        current.withLock { $0 = channel.begin(first) }
    }

    public func next(_ name: StaticString) {
        let previous = current.withLock { slot in
            defer { slot = channel.begin(name) }
            return slot
        }
        previous?.end()
    }

    public func finish() {
        let previous = current.withLock { slot in
            defer { slot = nil }
            return slot
        }
        previous?.end()
    }
}

public enum PerfTimeline {
    public static let isRecording = isEnabled(for: RuntimeConfiguration.current)

    public static func isEnabled(for configuration: RuntimeConfiguration) -> Bool {
        configuration.mode == .uiTest && (configuration.usesRealPasteboard || configuration.recordsPerfTimeline)
    }

    public static func now() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    }

    public static func line(channel: String, name: String, start: UInt64, end: UInt64) -> String {
        "\(channel)\t\(name)\t\(start)\t\(end)\n"
    }

    private struct State {
        var buffer: [String] = []
        var flushScheduled = false
        var immediateFlushEnqueued = false
        var exitHookInstalled = false
        var fileURL: URL?
    }

    private static let state = Mutex<State>(State())
    private static let fileQueue = DispatchQueue(label: "\(AppIdentity.bundleID).perf-timeline", qos: .utility)
    private static let flushThreshold = 512

    private struct RecordAction {
        let flushPreviousURL: URL?
        let flushPreviousLines: [String]
        let flushNow: Bool
        let scheduleFlush: Bool
        let installExitHook: Bool
        let url: URL
    }

    public static func record(channel: String, name: String, start: UInt64, end: UInt64) {
        let entry = line(channel: channel, name: name, start: start, end: end)
        let targetURL = AppPaths.supportDirectory.appendingPathComponent("perf-timeline.tsv")
        let action = state.withLock { current -> RecordAction in
            var previousURL: URL?
            var previousLines: [String] = []
            if let existing = current.fileURL, existing != targetURL {
                if !current.buffer.isEmpty {
                    previousURL = existing
                    previousLines = current.buffer
                    current.buffer.removeAll(keepingCapacity: true)
                }
                current.flushScheduled = false
                current.immediateFlushEnqueued = false
            }
            current.fileURL = targetURL
            current.buffer.append(entry)
            let needExitHook = !current.exitHookInstalled
            if needExitHook { current.exitHookInstalled = true }
            let now = current.buffer.count >= flushThreshold && !current.immediateFlushEnqueued
            if now { current.immediateFlushEnqueued = true }
            let schedule = !now && !current.immediateFlushEnqueued && !current.flushScheduled
            if schedule { current.flushScheduled = true }
            return RecordAction(
                flushPreviousURL: previousURL,
                flushPreviousLines: previousLines,
                flushNow: now,
                scheduleFlush: schedule,
                installExitHook: needExitHook,
                url: targetURL
            )
        }
        if action.installExitHook {
            atexit { PerfTimeline.flush() }
        }
        if let previousURL = action.flushPreviousURL, !action.flushPreviousLines.isEmpty {
            let previousLines = action.flushPreviousLines
            fileQueue.async { appendLines(previousLines, to: previousURL) }
        }
        if action.flushNow {
            fileQueue.async { writePending(to: action.url) }
        } else if action.scheduleFlush {
            fileQueue.asyncAfter(deadline: .now() + .milliseconds(200)) {
                writePending(to: action.url)
            }
        }
    }

    /// Synchronously flushes all buffered timeline rows to disk (called on app exit, `atexit`, overlay close, and
    /// tests).
    /// No-ops immediately when `record` has never been called so normal production runs do zero filesystem/queue work.
    public static func flush() {
        guard let url = state.withLock({ $0.fileURL }) else { return }
        fileQueue.sync {
            writePending(to: url)
        }
    }

    private static func writePending(to url: URL) {
        let lines = state.withLock { current -> [String] in
            current.flushScheduled = false
            current.immediateFlushEnqueued = false
            guard current.fileURL == url, !current.buffer.isEmpty else { return [] }
            let drained = current.buffer
            current.buffer.removeAll(keepingCapacity: true)
            return drained
        }
        appendLines(lines, to: url)
    }

    private static func appendLines(_ lines: [String], to url: URL) {
        guard !lines.isEmpty else { return }
        let payload = Data(lines.joined().utf8)
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: payload)
    }
}
