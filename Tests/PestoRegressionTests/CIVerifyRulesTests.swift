// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// The macOS `verify` job costs about twenty minutes a run. It runs on every pull request (including stacked ones)
/// and on pushes to `main`, but never repeats for content that already passed (a merge or rebase whose code tree
/// matches a previous green run hits the `seen` marker on Linux and skips every macOS part).
@Suite("CI verify skips what it need not repeat")
struct CIVerifyRulesTests {
    private func workflow() throws -> String {
        try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent(".github/workflows/ci.yml"), encoding: .utf8
        )
    }

    /// What the five parts share: their run rule and the pass marker. `verify` itself only aggregates.
    private func partJobs() throws -> [String] {
        let jobs = try WorkflowJobs(file: "ci.yml")
        return try ["lint-core", "build-hosted", "ios-unit", "ios-size", "macos-size"].map { try jobs.job($0) }
    }

    @Test("verify runs on stacked pull requests and pushes to main, skipping only unchanged or already-seen trees")
    func whenStackedOrPushedToMain_thenVerifyStillRuns() throws {
        for job in try partJobs() {
            #expect(!job.contains("github.base_ref == github.event.repository.default_branch"))
            #expect(!job.contains("github.event_name != 'push'"))
            #expect(job.contains("needs.detect-changes.outputs.code == 'true'"))
            #expect(job.contains("needs.detect-changes.outputs.seen != 'true'"))
        }
    }

    @Test("a stacked pull request retargeted to main runs verify again, so its earlier skip never lands it")
    func whenRetargeted_thenVerifyRunsAgain() throws {
        let retarget = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent(".github/workflows/retarget.yml"),
            encoding: .utf8
        )
        #expect(retarget.contains("types: [edited]"))
        #expect(retarget
            .contains("github.event.changes.base && github.base_ref == github.event.repository.default_branch"))
        #expect(retarget.contains(#"gh workflow run ci.yml --repo "$GITHUB_REPOSITORY" --ref "$HEAD_REF""#))
        #expect(!retarget.contains("\n  verify:"), "a job named verify here would add a skipped verify on a title edit")
        #expect(!retarget.contains("actions/checkout"), "it runs no code from the pull request")
        #expect(try !workflow().contains("edited"), "ci.yml itself never runs on an edit")
    }

    @Test("a green verify leaves a scoped tree marker, and a run that finds it skips every part")
    func whenTheTreeAlreadyPassed_thenEveryPartIsSkipped() throws {
        let text = try workflow()
        let jobs = try WorkflowJobs(file: "ci.yml")
        let lookup = try jobs.job("detect-changes")
        #expect(lookup.contains("actions/cache/restore@"))
        #expect(lookup.contains("lookup-only: true"), "a Linux runner only asks; no Mac starts for a pass")
        #expect(lookup.contains("key: verified-full-${{ steps.filter.outputs.tree }}"))
        #expect(lookup.contains("key: verified-mac-${{ steps.filter.outputs.tree }}"))
        #expect(lookup.contains("BASE_REF: ${{ github.base_ref }}"))
        #expect(!lookup.contains(#"base_ref="origin/${{ github.base_ref }}""#))
        let verify = try jobs.job("verify")
        #expect(verify.contains("actions/cache/save@"))
        let expectedKey = "verified-${{ needs.detect-changes.outputs.ios == 'true' && 'full' || 'mac' }}-"
            + "${{ needs.detect-changes.outputs.tree }}"
        #expect(verify.contains(expectedKey))
        #expect(text.contains("git ls-tree HEAD -- \"${code_paths[@]}\""), "the key is the merge's code paths")
        #expect(
            !text.contains("^{tree}"),
            "the key is not the pull request's head tree: a re-run after main moved is no pass"
        )
        for path in ["Sources", "Tests", "Pesto.resolved", "scripts", "Makefile", ".github/workflows"] {
            #expect(text.contains(path), "\(path) is part of what verify judges")
        }
        for job in try partJobs() {
            #expect(job.contains("needs.detect-changes.outputs.seen != 'true'"), "a part runs on a hit")
        }
        let save = try #require(verify.range(of: "actions/cache/save@"))
        let saveStep = String(verify[..<save.lowerBound]).components(separatedBy: "      - ").last ?? ""
        #expect(saveStep.contains("success()") || saveStep.contains("steps.gate.outcome == 'success'"))
        #expect(verify.contains("outputs.tree != ''"), "an empty tree must never name a marker")
    }

    @Test("a manual run has a tree too, so the marker key is never empty and one pass cannot cover every later run")
    func whenRunByHand_thenTheTreeIsStillHashed() throws {
        let detect = try WorkflowJobs(file: "ci.yml").job("detect-changes")
        let hash = try #require(detect.range(of: "git ls-tree HEAD"))
        let early = try #require(detect.range(of: "!= \"pull_request\""))
        #expect(hash.lowerBound < early.lowerBound, "the early exit for a push or a manual run came before the hash")
    }

    @Test("the folders the tests read as inputs are code: a change to them alone runs verify and changes its key")
    func whenOnlyDesignOrParkedLocalizationsChange_thenVerifyStillRuns() throws {
        let text = try workflow()
        let paths = try #require(text.components(separatedBy: "code_paths=(").dropFirst().first?
            .components(separatedBy: ")").first)
        let pattern = try #require(text.components(separatedBy: "code_pattern='").dropFirst().first?
            .components(separatedBy: "'").first)
        for folder in ["design", "localization"] {
            #expect(
                paths.split(whereSeparator: \.isWhitespace).contains(Substring(folder)),
                "\(folder) is not in the key"
            )
            #expect(pattern.contains("\(folder)/"), "a change to \(folder) alone skips verify")
        }
    }

    @Test("retarget.yml guards against closed PRs and deleted head branches")
    func whenRetargetRuns_thenItChecksOpenPRAndBranchExistence() throws {
        let retarget = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent(".github/workflows/retarget.yml"),
            encoding: .utf8
        )
        #expect(retarget.contains("github.event.pull_request.state == 'open'"))
        #expect(retarget.contains("git/ref/heads/"))
    }

    @Test("root lint, format, secrets, and merge-driver configs trigger verify and are owned by CODEOWNERS")
    func whenRootToolConfigChanges_thenVerifyRunsAndCodeownersCoversIt() throws {
        let text = try workflow()
        let paths = try #require(text.components(separatedBy: "code_paths=(").dropFirst().first?
            .components(separatedBy: ")").first)
        let pattern = try #require(text.components(separatedBy: "code_pattern='").dropFirst().first?
            .components(separatedBy: "'").first)
        let codeowners = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent(".github/CODEOWNERS"),
            encoding: .utf8
        )
        let pathTokens = Set(paths.split(whereSeparator: \.isWhitespace).map(String.init))
        for file in [".swiftlint.yml", ".swiftformat", ".gitleaks.toml", ".gitattributes"] {
            #expect(pathTokens.contains(file), "\(file) is missing from code_paths")
            let escaped = file.replacingOccurrences(of: ".", with: #"\."#)
            #expect(pattern.contains(escaped), "\(file) is missing from code_pattern")
            #expect(codeowners.contains("/\(file) "), "\(file) is missing from CODEOWNERS")
        }
        #expect(codeowners.contains("/Tests/ "), "/Tests/ is missing from CODEOWNERS")
    }

    @Test("CI part jobs publish verify summaries to GITHUB_STEP_SUMMARY")
    func whenPartJobCompletes_thenSummaryIsPublished() throws {
        for job in try partJobs() {
            #expect(job.contains("GITHUB_STEP_SUMMARY"))
        }
    }
}
