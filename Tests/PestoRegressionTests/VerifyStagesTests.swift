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
        let script = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent("scripts/verify.sh"), encoding: .utf8
        )
        // Without the plan switch this would start the real gate (an hour, real windows) from inside a test.
        try #require(script.contains("VERIFY_PRINT_PLAN"), "verify.sh has no plan mode; refusing to run it")
        let process = Process()
        process.executableURL = SourceTree.repositoryRoot.appendingPathComponent("scripts/verify.sh")
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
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
        for arguments in [["--stage=bogus"], ["--stage="], ["--stage=core", "--fast"], ["--stage=app", "--scoped"]] {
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
}
