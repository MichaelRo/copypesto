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
        var iosSize = "success"
        var macosSize = "success"
        var iosChanged = "true"
        var seen = "false"
        var code = "true"
        var docs = "false"
        var repoScans = "skipped"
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
            iosSize: "skipped",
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
            name: "the iOS size job was skipped although its code changed",
            detect: "success",
            lintCore: "success",
            buildHosted: "success",
            iosUnit: "success",
            iosSize: "skipped",
            passes: false
        ),
        Row(
            name: "the iOS size job failed",
            detect: "success",
            lintCore: "success",
            buildHosted: "success",
            iosUnit: "success",
            iosSize: "failure",
            passes: false
        ),
        Row(
            name: "the macOS size job failed",
            detect: "success",
            lintCore: "success",
            buildHosted: "success",
            iosUnit: "success",
            macosSize: "failure",
            passes: false
        ),
        Row(
            name: "the iOS part failed although nothing it builds changed",
            detect: "success",
            lintCore: "success",
            buildHosted: "success",
            iosUnit: "failure",
            iosSize: "skipped",
            iosChanged: "false",
            passes: false
        ),
        Row(
            name: "this content already passed and every part was skipped",
            detect: "success",
            lintCore: "skipped",
            buildHosted: "skipped",
            iosUnit: "skipped",
            iosSize: "skipped",
            macosSize: "skipped",
            seen: "true",
            passes: true
        ),
        Row(
            name: "this content already passed but a part failed",
            detect: "success",
            lintCore: "failure",
            buildHosted: "skipped",
            iosUnit: "skipped",
            iosSize: "skipped",
            macosSize: "skipped",
            seen: "true",
            passes: false
        ),
        Row(
            name: "only docs changed and the repository scans passed",
            detect: "success",
            lintCore: "skipped",
            buildHosted: "skipped",
            iosUnit: "skipped",
            iosSize: "skipped",
            macosSize: "skipped",
            code: "false",
            docs: "true",
            repoScans: "success",
            passes: true
        ),
        Row(
            name: "only docs changed and the repository scans failed",
            detect: "success",
            lintCore: "skipped",
            buildHosted: "skipped",
            iosUnit: "skipped",
            iosSize: "skipped",
            macosSize: "skipped",
            code: "false",
            docs: "true",
            repoScans: "failure",
            passes: false
        ),
        Row(
            name: "only docs changed and the repository scans never ran",
            detect: "success",
            lintCore: "skipped",
            buildHosted: "skipped",
            iosUnit: "skipped",
            iosSize: "skipped",
            macosSize: "skipped",
            code: "false",
            docs: "true",
            passes: false
        ),
        Row(
            name: "this code already passed but its new docs were not scanned",
            detect: "success",
            lintCore: "skipped",
            buildHosted: "skipped",
            iosUnit: "skipped",
            iosSize: "skipped",
            macosSize: "skipped",
            seen: "true",
            docs: "true",
            passes: false
        ),
        Row(
            name: "this code already passed and its new docs were scanned",
            detect: "success",
            lintCore: "skipped",
            buildHosted: "skipped",
            iosUnit: "skipped",
            iosSize: "skipped",
            macosSize: "skipped",
            seen: "true",
            docs: "true",
            repoScans: "success",
            passes: true
        )
    ]

    @Test("the check passes only when every part succeeded or was meant to skip", arguments: rows)
    func whenThePartsEndThisWay_thenTheCheckSaysSo(row: Row) throws {
        let process = Process()
        process.executableURL = SourceTree.repositoryRoot.appendingPathComponent("scripts/ci-verify-gate.sh")
        process.environment = [
            "PATH": "/usr/bin:/bin",
            "DETECT": row.detect, "LINT_CORE": row.lintCore, "BUILD_HOSTED": row.buildHosted,
            "IOS_UNIT": row.iosUnit, "IOS_SIZE": row.iosSize, "MACOS_SIZE": row.macosSize,
            "IOS_CHANGED": row.iosChanged, "SEEN": row.seen,
            "CODE_CHANGED": row.code, "DOCS_CHANGED": row.docs, "REPO_SCANS": row.repoScans
        ]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        #expect((process.terminationStatus == 0) == row.passes)
    }
}
