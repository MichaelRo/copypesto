// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// `scripts/retry.sh attempts delay command…`: the release job's way past a service that fails once.
@Suite("Retrying a command that fails once")
struct RetryScriptTests {
    private func run(_ arguments: [String]) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = SourceTree.repositoryRoot.appendingPathComponent("scripts/retry.sh")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(bytes: data, encoding: .utf8) ?? "")
    }

    private func counter() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("retry-\(UUID().uuidString)")
    }

    @Test("a command that fails twice and then succeeds passes within three attempts")
    func whenTheThirdAttemptSucceeds_thenItPasses() throws {
        let file = counter()
        defer { try? FileManager.default.removeItem(at: file) }
        let script = "echo x >> '\(file.path)'; [ $(wc -l < '\(file.path)') -ge 3 ]"
        let result = try run(["3", "0", "sh", "-c", script])
        #expect(result.status == 0)
        #expect(try String(contentsOf: file, encoding: .utf8).split(separator: "\n").count == 3)
    }

    @Test("a command that always fails runs exactly that many times and keeps its exit status")
    func whenEveryAttemptFails_thenItStopsWithTheCommandsStatus() throws {
        let file = counter()
        defer { try? FileManager.default.removeItem(at: file) }
        let result = try run(["2", "0", "sh", "-c", "echo x >> '\(file.path)'; exit 7"])
        #expect(result.status == 7)
        #expect(try String(contentsOf: file, encoding: .utf8).split(separator: "\n").count == 2)
    }

    @Test("a missing or non-numeric count is refused before anything runs")
    func whenTheArgumentsAreWrong_thenNothingRuns() throws {
        #expect(try run(["x", "0", "true"]).status == 2)
        #expect(try run(["3"]).status == 2)
    }
}
