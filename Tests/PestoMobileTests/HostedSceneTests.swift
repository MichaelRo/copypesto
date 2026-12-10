// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// A test that draws in the app's window waits for the scene iOS connects late, and fails clearly if it never does.
@Suite("Hosted tests wait for the app's window scene")
@MainActor
struct HostedSceneTests {
    @Test("a scene that connects after a few checks is found, not reported missing")
    func whenTheValueAppearsLate_thenTheWaitReturnsIt() async throws {
        var checks = 0
        let found = try await HostedScene.wait(for: "scene", poll: .milliseconds(1)) { () -> String? in
            checks += 1
            return checks < 3 ? nil : "scene"
        }
        #expect(found == "scene")
        #expect(checks == 3)
    }

    @Test("a scene that never connects fails at the deadline and says what was missing")
    func whenTheValueNeverAppears_thenTheWaitThrowsAtTheDeadline() async {
        let clock = ContinuousClock()
        let started = clock.now
        await #expect {
            try await HostedScene.wait(for: "window scene", timeout: .milliseconds(100), poll: .milliseconds(5)) {
                String?.none
            }
        } throws: { error in
            "\(error)" == "the hosted app had no window scene after 0.1 seconds"
        }
        #expect(clock.now - started >= .milliseconds(100))
    }

    @Test("the hosted app's scene and window are found")
    func whenHosted_thenTheSceneAndAWindowAreFound() async throws {
        _ = try await HostedScene.scene()
        #expect(try await !HostedScene.windows().isEmpty)
    }

    @Test("no hosted test looks the scene up itself, where a late scene fails or skips it")
    func whenScanned_thenEverySceneLookupWaits() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "HostedScene.swift" }
        #expect(files.count > 50, "the iOS tests moved")
        for file in files where file.lastPathComponent != "HostedSceneTests.swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(!text.contains("as? UIWindowScene"), "\(file.lastPathComponent) looks the scene up without waiting")
        }
    }
}
