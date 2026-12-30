// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// `.github/workflows/benchmarks.yml` runs automated CPU, memory, and latency checks after `CI` succeeds on `main`.
/// Keep its permissions minimal, third-party actions pinned to commit SHAs, and `scripts/bench-thresholds.json` valid.
@Suite("Benchmark workflow and thresholds")
struct BenchmarkWorkflowTests {
    private let root = SourceTree.repositoryRoot

    @Test("benchmarks.yml pins actions to SHAs, uses read-only permissions, and sequences after CI on main")
    func whenReadingWorkflow_thenSecurityAndTriggerInvariantsHold() throws {
        let text = try String(
            contentsOf: root.appendingPathComponent(".github/workflows/benchmarks.yml"),
            encoding: .utf8
        )
        #expect(text.contains("workflow_run:"))
        #expect(text.contains("workflows: [\"CI\"]"))
        #expect(text.contains("branches: [main]"))
        #expect(text.contains("workflow_dispatch:"))
        #expect(text.contains("github.event.workflow_run.event == 'push'"))
        #expect(text.contains("github.event.workflow_run.conclusion == 'success'"))
        #expect(text.contains("github.event.workflow_run.head_sha"))
        #expect(text.contains("detect-bench-changes:"))
        #expect(text.contains("runs-on: ubuntu-24.04"))
        #expect(text.contains("contents: read"))
        #expect(!text.contains("contents: write"))
        #expect(text.contains("persist-credentials: false"))
        #expect(text.contains("scripts/bench-ci.sh"))

        for line in text.split(separator: "\n") {
            let raw = String(line)
            guard raw.contains("uses:") else { continue }
            let match = raw.firstMatch(of: /uses:\s*[^@\s]+@([0-9a-f]{40})\b/)
            #expect(match != nil, "action is not pinned to a 40-char commit SHA: \(raw)")
        }
    }

    @Test("desktop benchmarks run by default and can be skipped only on a manual dispatch")
    func whenReadingWorkflow_thenProfileRunsByDefault() throws {
        let text = try String(
            contentsOf: root.appendingPathComponent(".github/workflows/benchmarks.yml"),
            encoding: .utf8
        )
        #expect(text.contains("type: boolean\n        default: true"))
        let skipsProfile = "PESTO_BENCH_SKIP_PROFILE: "
            + "${{ github.event_name == 'workflow_dispatch' && !inputs.profile && '1' || '0' }}"
        #expect(text.contains(skipsProfile))
        #expect(text.contains("if: env.PESTO_BENCH_SKIP_PROFILE == '0'"))
    }

    @Test("bench-thresholds.json is valid JSON with local and CI limits for every metric")
    func whenReadingThresholds_thenEveryMetricHasValidLimits() throws {
        let data = try Data(contentsOf: root.appendingPathComponent("scripts/bench-thresholds.json"))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let metrics = try #require(object["metrics"] as? [String: Any])
        #expect(metrics.count >= 12)
        for (key, value) in metrics {
            let entry = try #require(value as? [String: Any], "\(key) must be an object")
            let localMax = try #require(entry["local_max"] as? Double, "\(key) missing local_max")
            let ciMax = try #require(entry["ci_max"] as? Double, "\(key) missing ci_max")
            #expect(localMax > 0, "\(key) local_max must be positive")
            #expect(ciMax >= localMax, "\(key) ci_max must be >= local_max")
            _ = try #require(entry["unit"] as? String, "\(key) missing unit")
            _ = try #require(entry["label"] as? String, "\(key) missing label")
        }
    }

    @Test("bench_report.py, review_grid.py, and profile-scroll unit test suites pass")
    func whenRunningPythonToolingTests_thenAllPass() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.currentDirectoryURL = root
        process.arguments = [
            "python3", "-m", "unittest",
            "scripts/test_bench_report.py",
            "scripts/test_review_grid.py",
            "scripts/profile-scroll/test_scroll_cadence.py",
            "scripts/profile-scroll/test_check_budget.py"
        ]
        let stderrPipe = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = stderrPipe
        try process.run()
        process.waitUntilExit()
        let stderr = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        #expect(process.terminationStatus == 0, "python unittest failed: \(stderr)")
    }
}
