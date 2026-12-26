// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("DiskImageEjection")
struct DiskImageEjectionTests {
    @Test("only an app at the top of a read-only volume has something to eject")
    func whenAskedForTheVolume_thenOnlyADiskImageHasOne() {
        func volume(_ path: String, readOnly: Bool = true) -> String? {
            DiskImageEjection.volume(of: URL(fileURLWithPath: path), isReadOnly: { _ in readOnly })
        }

        #expect(volume("/Volumes/Pesto 1/Pesto.app") == "/Volumes/Pesto 1")
        #expect(volume("/Volumes/Work/Pesto.app", readOnly: false) == nil, "an external drive stays mounted")
        #expect(volume("/Volumes/Work/Apps/Pesto.app") == nil)
        #expect(volume("/Applications/Pesto.app") == nil)
        #expect(volume("/Volumes") == nil)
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
        app.arguments = ["2"]
        try app.run()
        let helper = Process()
        helper.executableURL = DiskImageEjection.shell
        let waitOnly = DiskImageEjection.script.components(separatedBy: "\n")[0]
        helper.arguments = ["-c", waitOnly, "/Volumes/None", String(app.processIdentifier)]

        try helper.run()
        Thread.sleep(forTimeInterval: 0.5)
        #expect(app.isRunning)
        #expect(helper.isRunning, "it let go while the copy was still running")
        // Reaped here, as launchd does for a real app: an unreaped child still answers `kill -0`.
        app.waitUntilExit()
        helper.waitUntilExit()

        #expect(helper.terminationStatus == 0)
    }
}
