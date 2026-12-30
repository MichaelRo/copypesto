// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Perf timeline", .serialized)
struct PerfTimelineTests {
    @Test("a normal or hosted launch records no timeline")
    func whenNotBenchLaunch_thenDisabled() {
        let normal = RuntimeConfiguration(mode: .normal, session: "s", seed: .basic, accessibility: .trusted)
        var uiTest = RuntimeConfiguration(mode: .uiTest, session: "s", seed: .basic, accessibility: .trusted)
        #expect(!PerfTimeline.isEnabled(for: normal))
        #expect(!PerfTimeline.isEnabled(for: uiTest))
        uiTest.usesRealPasteboard = true
        #expect(PerfTimeline.isEnabled(for: uiTest))
        uiTest.usesRealPasteboard = false
        uiTest.recordsPerfTimeline = true
        #expect(PerfTimeline.isEnabled(for: uiTest), "the scroll bench records without taking over the clipboard")
        var hosted = RuntimeConfiguration(mode: .hostedTests, session: "s", seed: .basic, accessibility: .trusted)
        hosted.usesRealPasteboard = true
        #expect(!PerfTimeline.isEnabled(for: hosted))
    }

    @Test("a line holds the channel, the stage and the start and end on the system uptime clock")
    func whenFormatted_thenTabSeparated() {
        #expect(PerfTimeline
            .line(channel: "Paste", name: "activate", start: 10, end: 25) == "Paste\tactivate\t10\t25\n")
    }

    @Test("the clock is the uptime clock the bench's other processes read")
    func whenRead_thenUptimeNanoseconds() {
        let before = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let reading = PerfTimeline.now()
        let after = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        #expect(before <= reading && reading <= after)
    }

    @Test("Wave 6: PerfTimeline.record buffers in memory and flushes cleanly to perf-timeline.tsv")
    func whenRecordingAndFlushing_thenLinesWrittenInOrder() throws {
        let channel = "Buf-\(UUID().uuidString)"
        let fileURL = AppPaths.supportDirectory.appendingPathComponent("perf-timeline.tsv")
        PerfTimeline.record(channel: channel, name: "first", start: 100, end: 150)
        PerfTimeline.record(channel: channel, name: "second", start: 200, end: 250)
        PerfTimeline.flush()
        let content = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(content.contains("\(channel)\tfirst\t100\t150\n\(channel)\tsecond\t200\t250\n"))
    }

    @Test("Wave 6: concurrent record bursts past the 512-row threshold flush all rows without loss")
    func whenBurstingPastThresholdConcurrently_thenAllRowsPersist() async throws {
        let channel = "Burst-\(UUID().uuidString)"
        let fileURL = AppPaths.supportDirectory.appendingPathComponent("perf-timeline.tsv")
        let total = 600
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<total {
                group.addTask {
                    PerfTimeline.record(
                        channel: channel, name: "row-\(index)",
                        start: UInt64(index), end: UInt64(index + 1)
                    )
                }
            }
        }
        PerfTimeline.flush()
        let lines = try String(contentsOf: fileURL, encoding: .utf8)
            .split(separator: "\n")
            .filter { $0.hasPrefix("\(channel)\t") }
        #expect(lines.count == total)
    }

    @Test("Wave 6: buffered rows flush automatically after the 200 ms debounce timer")
    func whenRecordingWithoutManualFlush_thenTimerFlushesToDisk() async {
        let channel = "Timer-\(UUID().uuidString)"
        let fileURL = AppPaths.supportDirectory.appendingPathComponent("perf-timeline.tsv")
        PerfTimeline.record(channel: channel, name: "autoFlush", start: 10, end: 20)
        let expected = "\(channel)\tautoFlush\t10\t20\n"
        let deadline = ContinuousClock.now + .seconds(2)
        var found = false
        while ContinuousClock.now < deadline {
            if let text = try? String(contentsOf: fileURL, encoding: .utf8),
               text.contains(expected)
            {
                found = true
                break
            }
            try? await Task.sleep(for: .milliseconds(30))
        }
        #expect(found, "Expected 200 ms debounced background flush to write perf-timeline.tsv")
        PerfTimeline.flush()
    }
}
