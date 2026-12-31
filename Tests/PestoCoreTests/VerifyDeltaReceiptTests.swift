// SPDX-License-Identifier: MIT
import Foundation
import Testing

@Suite("A gate that carries steps over from an earlier whole pass")
struct VerifyDeltaReceiptTests {
    private static let scripts = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("scripts", isDirectory: true)

    private func run(_ executable: String, _ args: [String], in dir: URL) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        process.currentDirectoryURL = dir
        // A git hook exports GIT_DIR and friends, which would point these commands at the real repository.
        process.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(bytes: data, encoding: .utf8) ?? "")
    }

    private func git(_ args: String..., in dir: URL) throws -> String {
        let result = try run("/usr/bin/git", args, in: dir)
        try #require(result.status == 0, "\(result.output)")
        return result.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func commit(_ path: String, in dir: URL) throws -> String {
        let file = dir.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(path.utf8).write(to: file)
        _ = try git("add", path, in: dir)
        _ = try git("commit", "-q", "-m", path, in: dir)
        return try git("rev-parse", "HEAD", in: dir)
    }

    private func receipt(for commit: String, carriedFrom base: String? = nil, in dir: URL) throws -> String {
        var payload: [String: Any] = try [
            "tree": git("rev-parse", "HEAD^{tree}", in: dir), "commit": commit, "dirty": false, "full_gate": true,
            "result": "PASS", "run": "20261102-025000", "timestamp": "2026-11-02T00:50:00Z"
        ]
        if let base { payload["carried"] = ["commit": base, "steps": ["hosted", "memory"]] }
        return try String(bytes: JSONSerialization.data(withJSONObject: payload), encoding: .utf8) ?? ""
    }

    @Test("the release check works the carried steps out again and refuses them once the Mac app changed")
    func whenStepsWereCarriedOver_thenOnlyUnreachedOnesCount() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-verify-delta-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        _ = try git("init", "-q", in: dir)
        _ = try git("config", "user.email", "test@copypesto.net", in: dir)
        _ = try git("config", "user.name", "Pesto Test", in: dir)
        let base = try commit("README.md", in: dir)
        _ = try git("notes", "--ref=verify", "add", "-m", receipt(for: base, in: dir), base, in: dir)

        func check(_ head: String) throws -> (status: Int32, output: String) {
            let file = dir.appendingPathComponent("receipt.json")
            try receipt(for: head, carriedFrom: base, in: dir).write(to: file, atomically: true, encoding: .utf8)
            return try run(
                Self.scripts.appendingPathComponent("check-verify-receipt.sh").path,
                ["--repo", dir.path, "--receipt", file.path], in: dir
            )
        }
        let accepted = try check(commit("Sources/Mobile/Card.swift", in: dir))
        #expect(accepted.status == 0, "\(accepted.output)")

        let refused = try check(commit("Sources/Features/Card.swift", in: dir))
        #expect(refused.status != 0)
        #expect(refused.output.contains("reach carried steps"), "\(refused.output)")
    }

    @Test("the planner's own tests pass, one of which reads Pesto.yml for folders both apps build")
    func whenPlannerTestsRun_thenTheyPass() throws {
        let tests = Self.scripts.appendingPathComponent("test_verify_delta.py")
        let result = try run("/usr/bin/python3", [tests.path], in: FileManager.default.temporaryDirectory)
        #expect(result.status == 0, "\(result.output)")
    }
}
