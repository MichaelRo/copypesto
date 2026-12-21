// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// `scripts/check-macos-size.sh`, run on a small fixture archive with stand-in `nm`, `otool`, and `dyld_info`,
/// covering stripped executables paired with unstripped `.dSYM` files, `@rpath` linkage, and networkless checks.
@Suite("The macOS size check")
struct MacOSSizeScriptTests {
    private struct Fixture {
        let root: URL
        var app: URL {
            root.appendingPathComponent("Pesto.xcarchive/Products/Applications/Pesto.app")
        }

        var dsyms: URL {
            root.appendingPathComponent("Pesto.xcarchive/dSYMs")
        }

        var bin: URL {
            root.appendingPathComponent("bin")
        }
    }

    private struct Options {
        var frameworkNetworkSymbol = false
        var frameworkNetworkLibrary = false
        var controlsNetworkSymbol = false
        var decoderMissingCoreLink = false
        var decoderBadRpath = false
        var decoderDsymCoreCopy = false
        var duplicateFramework = false
    }

    private func writeInfoPlist(executable: String, to contentsDir: URL) throws {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
            <key>CFBundleExecutable</key><string>\(executable)</string>
        </dict></plist>
        """
        try Data(plist.utf8).write(to: contentsDir.appendingPathComponent("Info.plist"))
    }

    private func writeExecutable(_ content: String, to url: URL) throws {
        try Data(content.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private func writeToolStubs(in binDir: URL, options: Options) throws {
        let fwSymbol = options.frameworkNetworkSymbol
            ? "0000 T _$s9PestoCore18URLMetadataFetcherV"
            : "0000 T _$s9PestoCore9ClipModelC"
        let decoderDsymSymbol = options.decoderDsymCoreCopy
            ? "0000 T _$s9PestoCore9ClipModelC"
            : "0000 T _$s17PestoImageDecoder4mainyyF"
        let controlsDsymSymbol = options.controlsNetworkSymbol
            ? "0000 T _$s19PestoCoreNetworking18URLMetadataFetcherC"
            : "0000 T _$s13PestoControls4mainyyF"
        // Simulate stripped Release executables (only __mh_execute_header) paired with unstripped DWARF dSYMs.
        let nmStub = """
        #!/bin/sh
        for arg in "$@"; do last="$arg"; done
        case "$last" in
            */DWARF/PestoImageDecoder) printf '%s\\n' '\(decoderDsymSymbol)' ;;
            */DWARF/PestoControls) printf '%s\\n' '\(controlsDsymSymbol)' ;;
            *PestoCore) printf '%s\\n' '\(fwSymbol)' ;;
            *) printf '%s\\n' '0000000100000000 T __mh_execute_header' ;;
        esac
        """
        try writeExecutable(nmStub, to: binDir.appendingPathComponent("nm"))

        let fwLib = options.frameworkNetworkLibrary
            ? "/System/Library/Frameworks/CFNetwork.framework/Versions/A/CFNetwork"
            : "/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation"
        let decoderLink = options.decoderMissingCoreLink
            ? "/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation"
            : "@rpath/PestoCore.framework/Versions/A/PestoCore"
        let decoderRpath = options.decoderBadRpath
            ? "@executable_path/../Frameworks"
            : "@executable_path/../../../../Frameworks"
        let otoolStub = """
        #!/bin/sh
        flag="$1"
        target="$2"
        if [ "$flag" = "-L" ]; then
            case "$target" in
                *PestoCore) printf '\\t%s\\n' '\(fwLib)' ;;
                *PestoImageDecoder) printf '\\t%s\\n' '\(decoderLink)' ;;
                *) printf '\\t%s\\n' '@rpath/PestoCore.framework/Versions/A/PestoCore' ;;
            esac
        else
            case "$target" in
                */Contents/MacOS/Pesto) printf '         path @executable_path/../Frameworks (offset 12)\\n' ;;
                *PestoImageDecoder) printf '         path %s (offset 12)\\n' '\(decoderRpath)' ;;
                *) printf '         path @executable_path/../../../../Frameworks (offset 12)\\n' ;;
            esac
        fi
        """
        try writeExecutable(otoolStub, to: binDir.appendingPathComponent("otool"))

        let dyldStub = """
        #!/bin/sh
        for arg in "$@"; do last="$arg"; done
        case "$last" in
            *PestoCore) printf '  0x0000 _NSLog (from Foundation)\\n' ;;
            *) printf '  0x0000 _$s9PestoCore9ClipModelCMa (from PestoCore)\\n' ;;
        esac
        """
        try writeExecutable(dyldStub, to: binDir.appendingPathComponent("dyld_info"))
    }

    private func makeFixture(_ options: Options = Options()) throws -> Fixture {
        let fileManager = FileManager.default
        let fixture = Fixture(root: fileManager.temporaryDirectory
            .appendingPathComponent("macos-size-\(UUID().uuidString)"))
        let macOSDir = fixture.app.appendingPathComponent("Contents/MacOS")
        let frameworkDir = fixture.app.appendingPathComponent("Contents/Frameworks/PestoCore.framework/Versions/A")
        let decoderContents = fixture.app.appendingPathComponent("Contents/XPCServices/PestoImageDecoder.xpc/Contents")
        let decoderDir = decoderContents.appendingPathComponent("MacOS")
        let controlsContents = fixture.app.appendingPathComponent("Contents/PlugIns/PestoControls.appex/Contents")
        let controlsDir = controlsContents.appendingPathComponent("MacOS")
        let decoderDsymDir = fixture.dsyms.appendingPathComponent("PestoImageDecoder.xpc.dSYM/Contents/Resources/DWARF")
        let controlsDsymDir = fixture.dsyms.appendingPathComponent("PestoControls.appex.dSYM/Contents/Resources/DWARF")

        for dir in [macOSDir, frameworkDir, decoderDir, controlsDir, decoderDsymDir, controlsDsymDir, fixture.bin] {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        if options.duplicateFramework {
            let nested = decoderContents.appendingPathComponent("Frameworks/PestoCore.framework")
            try fileManager.createDirectory(at: nested, withIntermediateDirectories: true)
        }

        try Data("app".utf8).write(to: macOSDir.appendingPathComponent("Pesto"))
        try Data("fw".utf8).write(to: frameworkDir.appendingPathComponent("PestoCore"))
        try Data("xpc".utf8).write(to: decoderDir.appendingPathComponent("PestoImageDecoder"))
        try Data("appex".utf8).write(to: controlsDir.appendingPathComponent("PestoControls"))
        try Data("dwarf".utf8).write(to: decoderDsymDir.appendingPathComponent("PestoImageDecoder"))
        try Data("dwarf".utf8).write(to: controlsDsymDir.appendingPathComponent("PestoControls"))
        try writeInfoPlist(executable: "PestoImageDecoder", to: decoderContents)
        try writeInfoPlist(executable: "PestoControls", to: controlsContents)
        try writeToolStubs(in: fixture.bin, options: options)

        return fixture
    }

    private func run(on fixture: Fixture) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = SourceTree.repositoryRoot.appendingPathComponent("scripts/check-macos-size.sh")
        process.arguments = [fixture.app.path, "50"]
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

    @Test("a clean archive with one shared networkless PestoCore.framework passes")
    func whenBundleIsClean_thenCheckPasses() throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 0, "\(result.output)")
        #expect(result.output.contains("ok:"))
    }

    @Test("network symbols in PestoCore.framework fail the check")
    func whenFrameworkCarriesNetworkSymbols_thenCheckFails() throws {
        let fixture = try makeFixture(Options(frameworkNetworkSymbol: true))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 1)
        #expect(result.output.contains("PestoCore.framework carries network symbols"))
    }

    @Test("a network framework linked into PestoCore.framework fails the check")
    func whenFrameworkLinksNetworkFramework_thenCheckFails() throws {
        let fixture = try makeFixture(Options(frameworkNetworkLibrary: true))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 1)
        #expect(result.output.contains("PestoCore.framework links a network framework"))
    }

    @Test("network symbols in PestoControls.appex dSYM fail the check even on a stripped binary")
    func whenControlsCarriesNetworkSymbols_thenCheckFails() throws {
        let fixture = try makeFixture(Options(controlsNetworkSymbol: true))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 1)
        #expect(result.output.contains("PestoControls.appex dSYM carries network symbols"))
    }

    @Test("an XPC helper not linking PestoCore.framework fails the check")
    func whenXPCMissingCoreLink_thenCheckFails() throws {
        let fixture = try makeFixture(Options(decoderMissingCoreLink: true))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 1)
        #expect(result.output.contains("does not link @rpath/PestoCore.framework"))
    }

    @Test("an XPC helper with wrong LC_RPATH fails the check")
    func whenXPCHasWrongRpath_thenCheckFails() throws {
        let fixture = try makeFixture(Options(decoderBadRpath: true))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 1)
        #expect(result.output.contains("missing expected LC_RPATH"))
    }

    @Test("defined PestoCore symbols in a stripped XPC helper's dSYM fail the check")
    func whenXPCDsymCarriesCoreCopy_thenCheckFails() throws {
        let fixture = try makeFixture(Options(decoderDsymCoreCopy: true))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 1)
        #expect(result.output.contains("carries 1 PestoCore symbols of its own"))
    }

    @Test("a second embedded PestoCore.framework fails the check")
    func whenFrameworkIsDuplicated_thenCheckFails() throws {
        let fixture = try makeFixture(Options(duplicateFramework: true))
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let result = try run(on: fixture)
        #expect(result.status == 1)
        #expect(result.output.contains("expected PestoCore.framework once"))
    }
}
