// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("DiskImageEjection")
struct DiskImageEjectionTests {
    @Test("only a copy that runs from a mounted volume has something to eject")
    func whenAskedForTheVolume_thenOnlyADiskImageHasOne() {
        #expect(DiskImageEjection.volume(of: URL(fileURLWithPath: "/Volumes/Pesto 1/Pesto.app")) == "/Volumes/Pesto 1")
        #expect(DiskImageEjection.volume(of: URL(fileURLWithPath: "/Applications/Pesto.app")) == nil)
        #expect(DiskImageEjection.volume(of: URL(fileURLWithPath: "/Volumes")) == nil)
    }

    @Test("the volume's name never becomes part of the script")
    func whenTheVolumeHasAnOddName_thenItIsOnlyAnArgument() {
        let name = "/Volumes/a\"; touch /tmp/x; \""

        let arguments = DiskImageEjection.arguments(volume: name, waitingFor: 42)

        #expect(arguments == ["-c", DiskImageEjection.script, name, "42"])
        #expect(!DiskImageEjection.script.contains("touch"))
    }

    @Test("it waits for the running copy to quit before it lets the volume go")
    func whenTheCopyIsStillRunning_thenItWaits() throws {
        let app = Process()
        app.executableURL = URL(fileURLWithPath: "/bin/sleep")
        app.arguments = ["1"]
        try app.run()
        let helper = Process()
        helper.executableURL = DiskImageEjection.shell
        let waitOnly = DiskImageEjection.script.components(separatedBy: "\n")[0]
        helper.arguments = ["-c", waitOnly, "/Volumes/None", String(app.processIdentifier)]

        try helper.run()
        // Reaped here, as launchd does for a real app: an unreaped child still answers `kill -0`.
        app.waitUntilExit()
        helper.waitUntilExit()

        #expect(!app.isRunning)
        #expect(helper.terminationStatus == 0)
    }
}
