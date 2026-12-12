// SPDX-License-Identifier: MIT
import Darwin
import XCTest

@MainActor
final class SyncMovieTests: PestoUITestCase {
    func test_whenAnotherLibrarySendsAClip_thenItArrivesAndPastes() throws {
        guard let tool = ProcessInfo.processInfo.environment["PESTO_MOVIE_PEER"] else {
            throw XCTSkip("Run scripts/feature-movie.sh sync with the isolated peer.")
        }
        let recovery = setUpLibrary()
        try withPeer(tool, recovery: recovery) { send in
            try recordArrival(send: send)
        }
    }

    private func setUpLibrary() -> String {
        launch(
            seed: "empty",
            defaults: ["hasOnboarded": "true", "appearanceMode": movieAppearance, "cardSize": "large"],
            backdrop: "plain",
            motion: true
        )
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Data")).click()
        element(AccessibilityID.syncSwitch).click()
        element(AccessibilityID.syncTurnOnButton).click()
        let key = element(AccessibilityID.syncRecoveryKeyText)
        XCTAssertTrue(key.waitUntilExists(timeout: 10))
        let recovery = key.value as? String ?? key.label
        app.buttons["Done"].click()
        settingsWindow.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(settingsWindow.waitForNonExistence(timeout: 5))

        return recovery
    }

    private func withPeer(_ tool: String, recovery: String, run: ((String) throws -> Void) throws -> Void) throws {
        let peer = Process()
        let input = Pipe()
        let root = workDirectory.appendingPathComponent("peer")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        peer.executableURL = URL(fileURLWithPath: tool)
        peer.environment = [
            "XCTestSessionIdentifier": session + "-peer",
            "TMPDIR": root.path
        ]
        peer.arguments = [
            "-UITestMode", "--store-dir", root.path, "--sync-dir",
            workDirectory.appendingPathComponent("Pesto Sync").path,
            "--device-id", "demo-peer", "--device-name", "Studio Mac"
        ]
        peer.standardInput = input
        let output = Pipe()
        peer.standardOutput = output
        try peer.run()
        defer { if peer.isRunning { peer.terminate() } }
        struct Reply: Decodable {
            let ok: Bool
            let flow: String?
            let isEnabled: Bool?
        }
        @discardableResult
        func command(_ fields: [String: String]) throws -> Reply {
            try input.fileHandleForWriting.write(contentsOf: JSONEncoder().encode(fields) + Data([10]))
            let reader = output.fileHandleForReading
            var line = Data()
            let deadline = Date().addingTimeInterval(10)
            while line.last != 10 {
                var descriptor = pollfd(fd: reader.fileDescriptor, events: Int16(POLLIN), revents: 0)
                guard Date() < deadline, poll(&descriptor, 1, 10_000) > 0 else { throw CocoaError(.fileReadUnknown) }
                let bytes = reader.availableData
                guard !bytes.isEmpty else { throw CocoaError(.fileReadUnknown) }
                line.append(bytes)
            }
            let reply = try JSONDecoder().decode(Reply.self, from: line)
            XCTAssertTrue(reply.ok)
            return reply
        }
        try command(["op": "turnOn"])
        let join = try command(["op": "useRecoveryKey", "key": recovery])
        if join.flow == "joinOffer" { try command(["op": "confirmJoin"]) }
        XCTAssertEqual(try command(["op": "syncNow"]).isEnabled, true, join.flow ?? "no flow")
        try run { message in
            try command(["op": "copy", "text": message])
            try command(["op": "syncNow"])
        }
    }

    private func recordArrival(send: (String) throws -> Void) throws {
        Thread.sleep(forTimeInterval: 1)
        try "com.apple.Notes".write(
            to: workDirectory.appendingPathComponent("copy-source"),
            atomically: true,
            encoding: .utf8
        )
        copyToClipboard("Flight PS 142 to Genoa")
        showOverlay()
        Thread.sleep(forTimeInterval: 0.7)
        XCTAssertTrue(overlay.exists)
        let message = "Meet at Gate B7 at noon"
        XCTAssertFalse(card(containing: message).exists)
        let frame = element("marketing-backdrop").frame.integral
        let region = [frame.minX, frame.minY, frame.width, frame.height].map { String(Int($0)) }.joined(separator: ",")
        XCTContext.runActivity(named: "Recording region \(region)") { _ in }
        Thread.sleep(forTimeInterval: 3)
        XCTAssertTrue(overlay.exists)
        try send(message)
        let received = card(containing: message)
        XCTAssertTrue(received.waitUntilExists(timeout: 10))
        Thread.sleep(forTimeInterval: 3)
        received.doubleClick()
        XCTAssertEqual(waitForPaste(count: 1), [message])
        Thread.sleep(forTimeInterval: 5)
    }
}
