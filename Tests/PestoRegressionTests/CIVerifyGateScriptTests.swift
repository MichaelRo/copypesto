// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// `scripts/ci-verify-gate.sh`, the body of the `verify` check main's ruleset waits for, run on every combination
/// that matters: a part that failed, was cancelled or was skipped when it should have run fails the check.
@Suite("The verify check's verdict")
struct CIVerifyGateScriptTests {
    struct Row: CustomTestStringConvertible {
        let name: String
        let detect, lintCore, buildHosted, iosUnit: String
        var iosChanged = "true"
        var seen = "false"
        let passes: Bool
        var testDescription: String {
            name
        }
    }

    static let rows: [Row] = [
        Row(
            name: "every part succeeded",
            detect: "success",
            lintCore: "success",
            buildHosted: "success",
            iosUnit: "success",
            passes: true
        ),
        Row(
            name: "a part failed",
            detect: "success",
            lintCore: "success",
            buildHosted: "failure",
            iosUnit: "success",
            passes: false
        ),
        Row(
            name: "a part was cancelled",
            detect: "success",
            lintCore: "cancelled",
            buildHosted: "success",
            iosUnit: "success",
            passes: false
        ),
        Row(
            name: "a part that should have run was skipped",
            detect: "success",
            lintCore: "success",
            buildHosted: "skipped",
            iosUnit: "success",
            passes: false
        ),
        Row(
            name: "detect-changes failed",
            detect: "failure",
            lintCore: "skipped",
            buildHosted: "skipped",
            iosUnit: "skipped",
            passes: false
        ),
        Row(
            name: "the iOS part was skipped and nothing it builds changed",
            detect: "success",
            lintCore: "success",
            buildHosted: "success",
            iosUnit: "skipped",
            iosChanged: "false",
            passes: true
        ),
        Row(
            name: "the iOS part was skipped although its code changed",
            detect: "success",
            lintCore: "success",
            buildHosted: "success",
            iosUnit: "skipped",
            passes: false
        ),
        Row(
            name: "the iOS part failed although nothing it builds changed",
            detect: "success",
            lintCore: "success",
            buildHosted: "success",
            iosUnit: "failure",
            iosChanged: "false",
            passes: false
        ),
        Row(
            name: "this content already passed and every part was skipped",
            detect: "success",
            lintCore: "skipped",
            buildHosted: "skipped",
            iosUnit: "skipped",
            seen: "true",
            passes: true
        ),
        Row(
            name: "this content already passed but a part failed",
            detect: "success",
            lintCore: "failure",
            buildHosted: "skipped",
            iosUnit: "skipped",
            seen: "true",
            passes: false
        )
    ]

    @Test("the check passes only when every part succeeded or was meant to skip", arguments: rows)
    func whenThePartsEndThisWay_thenTheCheckSaysSo(row: Row) throws {
        let process = Process()
        process.executableURL = SourceTree.repositoryRoot.appendingPathComponent("scripts/ci-verify-gate.sh")
        process.environment = [
            "PATH": "/usr/bin:/bin",
            "DETECT": row.detect, "LINT_CORE": row.lintCore, "BUILD_HOSTED": row.buildHosted,
            "IOS_UNIT": row.iosUnit, "IOS_CHANGED": row.iosChanged, "SEEN": row.seen
        ]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        #expect((process.terminationStatus == 0) == row.passes)
    }
}
