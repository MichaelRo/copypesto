// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// One red iOS test used to mean re-running forty minutes of lint, Core tests, the build and the hosted tests.
/// `verify` is now the name of an aggregating job (main's ruleset waits for it) over three parts that re-run alone.
@Suite("CI job graph")
struct CIJobGraphTests {
    private static let parts = ["lint-core", "build-hosted", "ios-unit", "ios-size", "macos-size"]

    private func ci() throws -> WorkflowJobs {
        try WorkflowJobs(file: "ci.yml")
    }

    @Test("verify is the aggregating job and needs every part, so one failed part fails the check")
    func whenAPartFails_thenVerifyFails() throws {
        let workflow = try ci()
        let verify = try workflow.job("verify")
        #expect(try workflow.needs("verify") == Set(Self.parts + ["detect-changes", "repo-scans"]))
        let condition = try #require(verify.components(separatedBy: "runs-on:").first)
        #expect(
            condition.contains("if: >-\n      always() && (needs.detect-changes.result != 'success'\n"),
            "a failed or cancelled part, or a failed detect-changes, must still reach the check"
        )
        for part in Self.parts {
            #expect(
                verify
                    .contains(
                        "\(part.replacingOccurrences(of: "-", with: "_").uppercased()): ${{ needs.\(part).result }}"
                    ),
                "\(part)'s result is never read"
            )
        }
        #expect(verify.contains("DETECT: ${{ needs.detect-changes.result }}"))
        #expect(!verify.contains("scripts/verify.sh"), "the aggregate runs no tests itself")
        #expect(verify.contains("runs-on: ubuntu-24.04"), "the aggregate needs no Mac")
    }

    @Test("a skipped part passes only where the workflow meant to skip it")
    func whenAPartIsSkipped_thenOnlyAnExpectedSkipPasses() throws {
        let verify = try ci().job("verify")
        #expect(verify.contains("run: scripts/ci-verify-gate.sh"), "CIVerifyGateScriptTests tests the verdict")
        #expect(
            verify.contains("IOS_CHANGED: ${{ needs.detect-changes.outputs.ios }}"),
            "the iOS part skips when nothing it builds changed"
        )
        #expect(
            verify.contains("SEEN: ${{ needs.detect-changes.outputs.seen }}"),
            "every part skips when this content already passed"
        )
    }

    @Test("no part is called verify, and parts run in a 2-lane DAG within GitHub's macOS runner cap")
    func partsHaveTheirOwnNames() throws {
        let workflow = try ci()
        let expectedNeeds: [String: Set<String>] = [
            "lint-core": ["detect-changes"],
            "build-hosted": ["detect-changes"],
            "ios-unit": ["detect-changes", "build-hosted"],
            "macos-size": ["detect-changes", "lint-core"],
            "ios-size": ["detect-changes", "ios-unit"]
        ]
        for part in Self.parts {
            #expect(try workflow.job(part).contains("runs-on: xcode-27"))
            #expect(try workflow.needs(part) == expectedNeeds[part])
        }
        let wave1MacJobs = try Self.parts.filter { try workflow.needs($0) == ["detect-changes"] }
        #expect(wave1MacJobs.count <= 2, "Wave 1 must fan out at most 2 concurrent xcode-27 jobs")
        #expect(
            try !workflow.needs("macos-size").contains("ios-unit")
                && !workflow.needs("macos-size").contains("ios-size"),
            "macOS-only jobs must never depend on iOS-filtered jobs"
        )
        let others = ["detect-changes", "no-analytics", "repo-scans", "verify"]
        #expect(Set(workflow.jobs.keys) == Set(Self.parts + others))
    }

    @Test("each part runs only its own stage of scripts/verify.sh, and the stages together are the CI gate")
    func eachPartRunsOneStage() throws {
        let workflow = try ci()
        let commands = [
            "lint-core": "scripts/verify.sh --no-ui --stage=core",
            "build-hosted": "scripts/verify.sh --no-ui --stage=app",
            "ios-unit": "scripts/verify.sh --no-ui --stage=mobile",
            "ios-size": "make check-mobile-size",
            "macos-size": "make check-macos-size"
        ]
        for (part, command) in commands {
            let job = try workflow.job(part)
            #expect(job.contains(command), "\(part) does not run \(command)")
            if command.contains("scripts/verify.sh") {
                #expect(
                    job.components(separatedBy: "scripts/verify.sh").count == 2,
                    "\(part) runs more than one stage"
                )
            }
        }
        #expect(try !(workflow.job("ios-unit")).contains("PESTO_SKIP_MOBILE"), "the iOS part is the one that runs it")
    }

    @Test("every part checks code/seen, runs on stacked PRs and main pushes, and iOS parts keep their path filter")
    func partsKeepTheRunRule() throws {
        let workflow = try ci()
        for part in Self.parts {
            let job = try workflow.job(part)
            #expect(job.contains("needs.detect-changes.outputs.code == 'true'"))
            #expect(!job.contains("github.event_name != 'push'"))
            #expect(!job.contains("github.base_ref == github.event.repository.default_branch"))
            #expect(job.contains("needs.detect-changes.outputs.seen != 'true'"), "\(part) ignores the pass marker")
        }
        #expect(try workflow.job("ios-unit").contains("needs.detect-changes.outputs.ios == 'true'"))
        #expect(try workflow.job("ios-size").contains("needs.detect-changes.outputs.ios == 'true'"))
        let iosPattern = try #require(workflow.job("detect-changes").components(separatedBy: "ios_pattern='")
            .dropFirst().first?.components(separatedBy: "'").first)
        let iosMatcher = try NSRegularExpression(pattern: iosPattern)
        let checkIosSize = "scripts/check-ios-size.sh"
        #expect(
            iosMatcher.firstMatch(
                in: checkIosSize, range: NSRange(checkIosSize.startIndex..., in: checkIosSize)
            ) != nil,
            "scripts/check-ios-size.sh must trigger iOS CI jobs"
        )
    }

    @Test("a change to docs that skips the Core tests still runs the repository scans, which read those files")
    func whenOnlyDocsChange_thenTheScansRun() throws {
        let workflow = try ci()
        let scans = try workflow.job("repo-scans")
        #expect(scans.contains("needs.detect-changes.outputs.docs == 'true'"))
        #expect(scans.contains(
            "(needs.detect-changes.outputs.code != 'true' || needs.detect-changes.outputs.seen == 'true')"
        ))
        #expect(scans.contains("swift test --no-parallel --filter PestoRegressionTests"))
        let pattern = try #require(workflow.job("detect-changes").components(separatedBy: "docs_pattern='")
            .dropFirst().first?.components(separatedBy: "'").first)
        let matcher = try NSRegularExpression(pattern: pattern)
        for path in [
            "docs/guide/settings.md",
            "docs/retired-terms.txt",
            "decisions/README.md",
            "AGENTS.md",
            ".githooks/pre-push",
            ".claude/settings.json"
        ] {
            let range = NSRange(path.startIndex..., in: path)
            #expect(matcher.firstMatch(in: path, range: range) != nil, "\(path) alone would run no scan")
        }
        let verify = try workflow.job("verify")
        #expect(verify.contains("needs.detect-changes.outputs.docs == 'true'"), "verify skips, which reads as a pass")
        #expect(verify.contains("REPO_SCANS: ${{ needs.repo-scans.result }}"))
        let markers = verify.components(separatedBy: "needs.detect-changes.outputs.code == 'true' && success()")
        #expect(markers.count == 3, "a docs-only pass must never mark the code as passed")
    }

    @Test("every part uploads its own logs under its own name, even when it fails")
    func partsKeepTheirLogs() throws {
        let workflow = try ci()
        for part in Self.parts {
            let job = try workflow.job(part)
            #expect(job.contains("name: verify-logs-\(part)"))
            #expect(job.contains("if: always()"))
            #expect(job.contains("path: .build/verify/**"))
        }
    }

    @Test("the dependency cache holds only SwiftPM's download store, keyed by what pins it, with no fallback key")
    func cacheCannotServeAStaleResult() throws {
        let workflow = try ci()
        for part in Self.parts {
            let job = try workflow.job(part)
            #expect(job.contains("path: ~/Library/Caches/org.swift.swiftpm"))
            #expect(job.contains("hashFiles('Package.resolved', 'Pesto.resolved', 'Package.swift', 'Pesto.yml')"))
            #expect(!job.contains("restore-keys"), "a fallback key restores a store pinned by other files")
            #expect(!job.contains(".build/xcode\n") && !job.contains("DerivedData"), "build products are never cached")
        }
    }
}
