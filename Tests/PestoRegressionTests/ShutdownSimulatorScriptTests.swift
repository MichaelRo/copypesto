// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// `scripts/shutdown-simulator.sh`: the gate restarts each simulator, because one left booted for days runs out of open
/// files and stops saving settings (2027-01-01).
@Suite("Shutting a simulator down before the gate uses it")
struct ShutdownSimulatorScriptTests {
    private func shutDown(_ name: String, simctl: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        let script = """
        source scripts/shutdown-simulator.sh
        xcrun() {
          \(simctl)
        }
        shutdown_simulator "$1"
        """
        process.arguments = ["-euo", "pipefail", "-c", script, "bash", name]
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

    private let devices = """
    if [[ "$2" == list ]]; then
      echo '== Devices =='
      echo '-- iOS 27.2 --'
      echo '    iPhone 17 (841CDFEB-AF1C-4511-A5C0-BBB3902C9D90) (Booted) '
      echo '    iPhone 17e (E05D74FE-B92B-4850-AAC1-F71C272B3F7E) (Shutdown) '
      echo '    iPad Air 11-inch (M4) (4950EE11-F5E3-4AA8-84F2-F8A3B015E8B3) (Booted) '
      echo '-- iOS 18.6 --'
      echo '    iPhone 17 (702980F8-B271-4D67-8C75-70C62DE3CD82) (Shutdown) '
    else
      echo "$2 $3"
    fi
    """

    @Test("every simulator of that exact name is shut down, and no other")
    func whenANameIsGiven_thenOnlyItsSimulatorsAreShutDown() throws {
        #expect(try shutDown("iPhone 17", simctl: devices) == """
        shutdown 841CDFEB-AF1C-4511-A5C0-BBB3902C9D90
        shutdown 702980F8-B271-4D67-8C75-70C62DE3CD82

        """)
    }

    @Test("a name with parentheses finds its simulator")
    func whenTheNameHasParentheses_thenItsSimulatorIsShutDown() throws {
        #expect(try shutDown("iPad Air 11-inch (M4)", simctl: devices) == """
        shutdown 4950EE11-F5E3-4AA8-84F2-F8A3B015E8B3

        """)
    }

    @Test("a simulator that is already shut down is not a failure")
    func whenSimctlRefuses_thenTheGateGoesOn() throws {
        let refusing = devices.replacingOccurrences(of: "echo \"$2 $3\"", with: "return 149")
        #expect(try shutDown("iPhone 17", simctl: refusing).isEmpty)
    }

    @Test("the gate takes the function from the script")
    func whenTheGateRuns_thenItUsesTheHelper() throws {
        let gate = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent("scripts/verify.sh"), encoding: .utf8
        )
        #expect(gate.contains("source scripts/shutdown-simulator.sh"))
        #expect(!gate.contains("shutdown_simulator()"))
    }
}
