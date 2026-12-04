// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// `scripts/check-ios-size.sh`, run on a small fixture bundle with a stand-in `nm`, so the network-symbol guard is
/// tested on a symbol table as long as the real framework's.
@Suite("The iOS size check")
struct IOSSizeScriptTests {
    private struct Fixture {
        let root: URL
        var app: URL {
            root.appendingPathComponent("Pesto.app")
        }

        var bin: URL {
            root.appendingPathComponent("bin")
        }
    }

    private func makeFixture(nmPrintsNetworkSymbol: Bool) throws -> Fixture {
        let fileManager = FileManager.default
        let fixture = Fixture(root: fileManager.temporaryDirectory
            .appendingPathComponent("ios-size-\(UUID().uuidString)"))
        let framework = fixture.app.appendingPathComponent("Frameworks/PestoCore.framework")
        try fileManager.createDirectory(at: framework, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: fixture.bin, withIntermediateDirectories: true)
        for bundle in [fixture.app, framework] {
            try Data("<plist/>".utf8).write(to: bundle.appendingPathComponent("PrivacyInfo.xcprivacy"))
        }
        try Data("binary".utf8).write(to: framework.appendingPathComponent("PestoCore"))
        let first = nmPrintsNetworkSymbol ? "0000 T _$s9PestoCore18URLMetadataFetcherV" : "0000 T _first"
        let stub = """
        #!/bin/sh
        awk 'BEGIN { print "\(first)"; for (i = 0; i < 300000; i++) print "0000 T _symbol" i }'
        """
        let nm = fixture.bin.appendingPathComponent("nm")
        try Data(stub.utf8).write(to: nm)
        try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: nm.path)
        return fixture
    }

    private func run(on fixture: Fixture) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = SourceTree.repositoryRoot.appendingPathComponent("scripts/check-ios-size.sh")
        process.arguments = [fixture.app.path, "32"]
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = fixture.bin.path + ":" + (environment["PATH"] ?? "/usr/bin:/bin")
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(bytes: data, encoding: .utf8) ?? "")
    }

    @Test("network code in the shared framework fails the check, early in a long symbol table")
    func whenTheFrameworkCarriesNetworkSymbols_thenTheCheckFails() throws {
        let fixture = try makeFixture(nmPrintsNetworkSymbol: true)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 1)
        #expect(result.output.contains("carries network symbols"))
    }

    @Test("a framework with no network code passes")
    func whenTheFrameworkHasNoNetworkSymbols_thenTheCheckPasses() throws {
        let fixture = try makeFixture(nmPrintsNetworkSymbol: false)
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 0, "\(result.output)")
        #expect(result.output.contains("ok:"))
    }
}
