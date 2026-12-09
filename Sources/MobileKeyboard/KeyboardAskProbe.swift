// SPDX-License-Identifier: MIT
#if DEBUG
import Darwin
import Foundation
import os
import PestoCore

/// Measures whether Apple's on-device model fits in the keyboard's memory limit before Ask is offered there (ADR 0063
/// deferred it to this measurement). Debug builds only: a long press on the search key runs one question through
/// the same interpreter the app's Ask uses and reports the process footprint and the headroom iOS still allows.
enum KeyboardAskProbe {
    struct Sample: Equatable {
        let footprint: UInt64
        let available: UInt64
    }

    struct Report: Equatable {
        let before: Sample
        let after: Sample
        let peakFootprint: UInt64
        let milliseconds: Int
        let outcome: String

        var summary: String {
            let mb = { (bytes: UInt64) in String(format: "%.1f MB", Double(bytes) / 1_048_576) }
            return "Ask probe: \(outcome) in \(milliseconds) ms. Footprint \(mb(before.footprint)) → "
                + "\(mb(after.footprint)), peak \(mb(peakFootprint)). Headroom \(mb(before.available)) → "
                + "\(mb(after.available))."
        }
    }

    static let question = "the address I copied last week"
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "KeyboardAskProbe")

    static func sample() -> Sample {
        Sample(footprint: footprint(), available: UInt64(os_proc_available_memory()))
    }

    /// The figure Jetsam judges an extension by (`phys_footprint`), 0 if the kernel does not answer.
    static func footprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : 0
    }

    @MainActor
    static func run() async -> Report {
        let before = sample()
        let clock = ContinuousClock.now
        var peak = before.footprint
        let watcher = Task {
            while !Task.isCancelled {
                peak = max(peak, footprint())
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
        let outcome: String
        if OnDeviceQueryInterpreter.isAvailable {
            do {
                let query = try await OnDeviceQueryInterpreter().interpret(question)
                outcome = "answered, keywords \"\(query.keywords)\""
            } catch {
                outcome = "failed: \(error.localizedDescription)"
            }
        } else {
            outcome = "model unavailable"
        }
        watcher.cancel()
        let after = sample()
        let elapsed = ContinuousClock.now - clock
        let report = Report(
            before: before, after: after, peakFootprint: max(peak, after.footprint),
            milliseconds: Int(elapsed.components.seconds * 1000 + elapsed.components
                .attoseconds / 1_000_000_000_000_000),
            outcome: outcome
        )
        logger.notice("\(report.summary, privacy: .public)")
        return report
    }
}

extension KeyboardRootView {
    func runAskProbe() {
        askProbeReport = "Ask probe running…"
        Task { askProbeReport = await KeyboardAskProbe.run().summary }
    }
}
#endif
