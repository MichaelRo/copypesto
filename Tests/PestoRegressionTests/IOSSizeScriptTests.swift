// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// `scripts/check-ios-size.sh`, run on fixture bundles with stand-in `nm`, `otool`, and `dyld_info`, so the
/// network-symbol, companion-dSYM, linked-framework, and extension guards are all proven on symbol tables as long as
/// the real framework's.
@Suite("The iOS size check")
struct IOSSizeScriptTests {
    private struct Fixture {
        let root: URL
        let app: URL
        var bin: URL {
            root.appendingPathComponent("bin")
        }
    }

    private struct Options {
        var archiveLayout = false
        var nmPrintsNetworkSymbol = false
        var dsymPrintsNetworkSymbol = false
        var omitDSYM = false
        var otoolLinksNetworkFramework = false
        var otoolLinksHeavyFramework = false
        var dyldImportsNetworkSymbol = false
        var includeExtensionWithNetworkSymbol = false
    }

    private func makeFixture(_ options: Options = Options()) throws -> Fixture {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appendingPathComponent("ios-size-\(UUID().uuidString)")
        let archive = options.archiveLayout ? root.appendingPathComponent("Pesto.xcarchive") : nil
        let app = archive?.appendingPathComponent("Products/Applications/Pesto.app")
            ?? root.appendingPathComponent("Pesto.app")
        let dsymRoot = archive?.appendingPathComponent("dSYMs")

        let framework = app.appendingPathComponent("Frameworks/PestoCore.framework")
        let extFramework = app.appendingPathComponent("Frameworks/PestoExtensionCore.framework")
        let uiFramework = app.appendingPathComponent("Frameworks/PestoMobileUI.framework")
        let binDir = root.appendingPathComponent("bin")
        try fileManager.createDirectory(at: framework, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: extFramework, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: uiFramework, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: binDir, withIntermediateDirectories: true)
        for bundle in [app, framework, extFramework, uiFramework] {
            try Data("<plist/>".utf8).write(to: bundle.appendingPathComponent("PrivacyInfo.xcprivacy"))
        }
        try Data("binary".utf8).write(to: framework.appendingPathComponent("PestoCore"))
        try Data("binary".utf8).write(to: extFramework.appendingPathComponent("PestoExtensionCore"))
        try Data("binary".utf8).write(to: uiFramework.appendingPathComponent("PestoMobileUI"))

        if let dsymRoot {
            try fileManager.createDirectory(at: dsymRoot, withIntermediateDirectories: true)
            if !options.omitDSYM {
                try writeDSYM(bundle: "PestoCore.framework", executable: "PestoCore", in: dsymRoot)
                try writeDSYM(bundle: "PestoExtensionCore.framework", executable: "PestoExtensionCore", in: dsymRoot)
                try writeDSYM(bundle: "PestoMobileUI.framework", executable: "PestoMobileUI", in: dsymRoot)
            }
        }
        if options.includeExtensionWithNetworkSymbol {
            try writeWidgetExtension(in: app, dsymRoot: options.omitDSYM ? nil : dsymRoot)
        }
        try writeStubs(in: binDir, options: options)
        return Fixture(root: root, app: app)
    }

    private func writeDSYM(bundle: String, executable: String, in dsymRoot: URL) throws {
        let dwarf = dsymRoot.appendingPathComponent("\(bundle).dSYM/Contents/Resources/DWARF")
        try FileManager.default.createDirectory(at: dwarf, withIntermediateDirectories: true)
        try Data("dsym".utf8).write(to: dwarf.appendingPathComponent(executable))
    }

    private func writeWidgetExtension(in app: URL, dsymRoot: URL?) throws {
        let ext = app.appendingPathComponent("PlugIns/PestoWidget.appex")
        try FileManager.default.createDirectory(at: ext, withIntermediateDirectories: true)
        let infoPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>CFBundleExecutable</key><string>PestoWidget</string></dict></plist>
        """
        try Data(infoPlist.utf8).write(to: ext.appendingPathComponent("Info.plist"))
        try Data("<plist/>".utf8).write(to: ext.appendingPathComponent("PrivacyInfo.xcprivacy"))
        try Data("ext".utf8).write(to: ext.appendingPathComponent("PestoWidget"))
        if let dsymRoot {
            try writeDSYM(bundle: "PestoWidget.appex", executable: "PestoWidget", in: dsymRoot)
        }
    }

    private func writeStubs(in binDir: URL, options: Options) throws {
        let binFirst = options.nmPrintsNetworkSymbol ? "0000 T _$s9PestoCore18URLMetadataFetcherV" : "0000 T _first"
        let dsymFirst = options.dsymPrintsNetworkSymbol ? "0000 t _$s9PestoCore10URLSessionInternal" : "0000 T _first"
        let extFirst = options.includeExtensionWithNetworkSymbol ? "0000 t _URLSessionHelper" : "0000 T _ext"
        let nmStub = """
        #!/bin/sh
        target=""
        for arg in "$@"; do target="$arg"; done
        case "$target" in
          *.dSYM/*) first='\(dsymFirst)' ;;
          */PestoWidget) first='\(extFirst)' ;;
          *) first='\(binFirst)' ;;
        esac
        awk -v first="$first" 'BEGIN { print first; for (i = 0; i < 300000; i++) print "0000 T _symbol" i }'
        """
        try writeExecutable(nmStub, to: binDir.appendingPathComponent("nm"))

        let otoolLine = if options.otoolLinksNetworkFramework {
            "\t/System/Library/Frameworks/CFNetwork.framework/CFNetwork"
        } else if options.otoolLinksHeavyFramework {
            "\t/System/Library/Frameworks/SwiftData.framework/SwiftData"
        } else {
            "\t/System/Library/Frameworks/Foundation.framework/Foundation"
        }
        try writeExecutable("#!/bin/sh\nprintf '%s\\n' '\(otoolLine)'\n", to: binDir.appendingPathComponent("otool"))

        let dyldLine = options.dyldImportsNetworkSymbol
            ? "0x0000 _nw_connection_create (from Network)"
            : "0x0000 _NSLog (from Foundation)"
        try writeExecutable("#!/bin/sh\nprintf '%s\\n' '\(dyldLine)'\n", to: binDir.appendingPathComponent("dyld_info"))
    }

    private func writeExecutable(_ content: String, to url: URL) throws {
        try Data(content.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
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
        let fixture = try makeFixture(Options(nmPrintsNetworkSymbol: true))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 1)
        #expect(result.output.contains("carries network symbols"))
    }

    @Test("network symbol stripped from binary but present in companion dSYM fails inside an archive")
    func whenNetworkSymbolHidesInDSYM_thenTheCheckFails() throws {
        let fixture = try makeFixture(Options(archiveLayout: true, dsymPrintsNetworkSymbol: true))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 1)
        #expect(result.output.contains("dSYM carries network symbols"))
    }

    @Test("missing companion dSYM inside an xcarchive fails the check")
    func whenArchiveDSYMIsMissing_thenTheCheckFails() throws {
        let fixture = try makeFixture(Options(archiveLayout: true, omitDSYM: true))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 1)
        #expect(result.output.contains("missing companion dSYM"))
    }

    @Test("linking a network framework fails the check")
    func whenFrameworkLinksCFNetwork_thenTheCheckFails() throws {
        let fixture = try makeFixture(Options(otoolLinksNetworkFramework: true))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 1)
        #expect(result.output.contains("links a network framework"))
    }

    @Test("importing a network symbol via dyld fails the check")
    func whenFrameworkImportsNetworkSymbol_thenTheCheckFails() throws {
        let fixture = try makeFixture(Options(dyldImportsNetworkSymbol: true))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 1)
        #expect(result.output.contains("imports network symbols"))
    }

    @Test("an iOS extension carrying a network symbol fails the check")
    func whenExtensionCarriesNetworkSymbol_thenTheCheckFails() throws {
        let fixture = try makeFixture(Options(includeExtensionWithNetworkSymbol: true))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 1)
        #expect(result.output.contains("PestoWidget.appex carries network symbols"))
    }

    @Test("a clean archive with companion dSYMs and no network code passes")
    func whenTheArchiveHasNoNetworkSymbols_thenTheCheckPasses() throws {
        let fixture = try makeFixture(Options(archiveLayout: true))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 0, "\(result.output)")
        #expect(result.output.contains("ok:"))
    }

    @Test("PestoExtensionCore or an extension linking SwiftData fails the check (K1)")
    func whenExtensionLinksHeavyFramework_thenTheCheckFails() throws {
        let fixture = try makeFixture(Options(archiveLayout: true, otoolLinksHeavyFramework: true))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 1)
        #expect(result.output.contains("heavy framework"))
    }
}
