// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// `scripts/uitest-command.sh`: how a shell script hands a command to a `-UITestMode` Pesto, which reads and deletes a
/// `.cmd` file the moment it appears.
@Suite("Handing a command to a Pesto under test from a script")
struct UITestCommandScriptTests {
    private func bash(_ script: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-euo", "pipefail", "-c", script]
        process.currentDirectoryURL = SourceTree.repositoryRoot
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        return String(bytes: data, encoding: .utf8) ?? ""
    }

    @Test("a command is complete before the app can see it")
    func whenACommandIsSent_thenItsFileAppearsWhole() throws {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("uitest-command-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: work) }

        let output = try bash("""
        source scripts/uitest-command.sh
        mv() {
          echo "visible before the rename: $(find '\(work.path)' -name '*.cmd' | wc -l | tr -d ' ')"
          echo "renamed with: $(cat "$1")"
          command mv "$@"
        }
        uitest_command '\(work.path)' showOverlay
        echo "visible after: $(cat '\(work.path)'/commands/*.cmd)"
        """)

        #expect(output == """
        visible before the rename: 0
        renamed with: showOverlay
        visible after: showOverlay

        """)
    }

    @Test("no other script writes a command file itself")
    func whenAScriptSendsACommand_thenItUsesTheHelper() throws {
        let scripts = try SourceTree.files(
            in: "scripts", extensions: ["sh"], minimum: 20, under: SourceTree.repositoryRoot
        )
        let offenders = try scripts.filter { $0.lastPathComponent != "uitest-command.sh" }.filter {
            try String(contentsOf: $0, encoding: .utf8).contains(".cmd\"")
        }
        #expect(offenders.map(SourceTree.relativePath) == [])
    }
}
