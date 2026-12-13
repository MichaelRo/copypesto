// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// CI runs `scripts/verify.sh` in three jobs, one `--stage` each. The local gate with no stage must stay the whole
/// gate, and the stages together must be exactly what the one job used to run.
@Suite("verify.sh stages")
struct VerifyStagesTests {
    private struct Plan {
        let code: Int32
        let steps: [String]
        let output: String
    }

    private func plan(_ arguments: [String]) throws -> Plan {
        // A copy in an empty folder, with every tool the gate runs replaced by one that fails loudly: if the plan
        // switch stopped exiting, the copy would find no project and no tools instead of starting the real gate (an
        // hour, real windows) from inside a test.
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appendingPathComponent("verify-plan-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: root) }
        let scripts = root.appendingPathComponent("scripts")
        let stubs = root.appendingPathComponent("stubs")
        try fileManager.createDirectory(at: scripts, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: stubs, withIntermediateDirectories: true)
        let copy = scripts.appendingPathComponent("verify.sh")
        try fileManager.copyItem(at: SourceTree.repositoryRoot.appendingPathComponent("scripts/verify.sh"), to: copy)
        for tool in ["make", "xcodebuild", "swift", "xcrun", "pgrep", "caffeinate", "python3", "swiftlint", "git"] {
            let stub = stubs.appendingPathComponent(tool)
            try Data("#!/bin/sh\necho \"gate-started: \(tool)\" >&2\nexit 99\n".utf8).write(to: stub)
            try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.path)
        }
        let process = Process()
        process.executableURL = copy
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = stubs.path + ":/usr/bin:/bin"
        environment["VERIFY_PRINT_PLAN"] = "1"
        environment["VERIFY_CAFFEINATED"] = "1"
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(bytes: data, encoding: .utf8) ?? ""
        #expect(!output.contains("gate-started"), "the plan switch ran the gate: \(output)")
        let steps = output.split(separator: " ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        return Plan(code: process.terminationStatus, steps: process.terminationStatus == 0 ? steps : [], output: output)
    }

    @Test("with no stage the gate plans every step, in the order it always ran them")
    func whenNoStage_thenTheWholeGateRuns() throws {
        let full = try plan([])
        #expect(full.code == 0, "\(full.output)")
        #expect(full.steps == [
            "lint", "build", "release", "core", "memory", "memory_pictures", "shelf_bench", "first_open", "hosted",
            "mobile"
        ])
        #expect(try plan(["--no-ui"]).steps == ["lint", "build", "release", "core", "hosted", "mobile"])
        #expect(try plan(["--fast"]).steps == ["lint", "build", "core"])
    }

    @Test("the three stages are the CI gate: every step in exactly one, none lost")
    func whenStagesAreAdded_thenTheyEqualTheWholeGate() throws {
        for flags in [["--no-ui"], []] {
            let whole = try plan(flags).steps
            let staged = try ["core", "app", "mobile"].map { try plan(flags + ["--stage=\($0)"]).steps }
            #expect(staged.flatMap(\.self).sorted() == whole.sorted(), "\(flags): \(staged) vs \(whole)")
            #expect(Set(staged.flatMap(\.self)).count == whole.count, "a step is in two stages")
        }
        #expect(try plan(["--no-ui", "--stage=core"]).steps == ["lint", "core"])
        #expect(try plan(["--no-ui", "--stage=app"]).steps == ["build", "release", "hosted"])
        #expect(try plan(["--no-ui", "--stage=mobile"]).steps == ["mobile"])
    }

    @Test("an unknown stage, or a stage with --fast or --scoped, is refused before anything runs")
    func whenTheStageIsWrong_thenItExitsWithUsage() throws {
        for arguments in [
            ["--stage=bogus"], ["--stage="], ["--stage"], ["--stage", "core"], ["--stages=core"],
            ["--stage=core", "--fast"], ["--stage=app", "--scoped"]
        ] {
            let result = try plan(arguments)
            #expect(result.code == 2, "\(arguments): \(result.output)")
        }
    }

    @Test("the judge's floors stay per kind, so a stage judges only the step it ran")
    func whenAStageRuns_thenOnlyItsFloorApplies() throws {
        let script = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent("scripts/verify.sh"), encoding: .utf8
        )
        for kind in ["core", "hosted", "mobile"] {
            #expect(script.components(separatedBy: "verify_judge.py \(kind) ").count == 2, "\(kind) is judged once")
        }
        #expect(!script.contains("PESTO_SKIP_MOBILE:-0}\" == \"1\" ]] && [["), "no floor was loosened")
    }

    @Test("the iOS part of CI fails without its simulator instead of passing having run nothing")
    func whenTheMobileStageFindsNoSimulator_thenItFails() throws {
        let script = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent("scripts/verify.sh"), encoding: .utf8
        )
        #expect(script.contains("""
            if [[ -n "${CI:-}" && "$STAGE" != "mobile" ]]; then
              record "$label" "SKIP"
        """), "a missing simulator may skip only outside the iOS part")
    }

    @Test("verify.sh fails fast by default and supports --keep-going and --verbose")
    func whenStepFails_thenVerifyStopsEarlyUnlessKeepGoing() throws {
        let script = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent("scripts/verify.sh"), encoding: .utf8
        )
        #expect(script.contains("--keep-going"))
        #expect(script.contains("--verbose"))
        #expect(script.contains("verify_failures.py --mobile-tree"))
        #expect(try plan(["--fast", "--verbose"]).steps == ["lint", "build", "core"])
        #expect(try plan(["--fast", "--keep-going"]).steps == ["lint", "build", "core"])
    }

    @Test("verify-rerun-failed.sh selects PestoMobileCITests when run-meta.json has skip_ui=true")
    func whenRerunningNoUIMobile_thenCITestsSchemeIsUsed() throws {
        let rerun = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent("scripts/verify-rerun-failed.sh"),
            encoding: .utf8
        )
        #expect(rerun.contains("PestoMobileCITests"))
        #expect(rerun.contains("run-meta.json"))
    }

    @Test("--resume cannot be combined with --fast, --scoped or --stage")
    func whenResumeCombinedWithPartialFlags_thenItExitsWithUsage() throws {
        for arguments in [
            ["--resume", "--fast"],
            ["--resume=.build/verify/123", "--scoped"],
            ["--resume", "--stage=core"]
        ] {
            let result = try plan(arguments)
            #expect(result.code == 2, "\(arguments): \(result.output)")
        }
    }
}
