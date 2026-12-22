// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// `scripts/check-macos-size.sh`, run on a small fixture archive with stand-in `nm`, `otool`, and `dyld_info`,
/// covering `-arch all` scanning, stripped executables paired with unstripped `.dSYM` files, required nested bundles,
/// exact `@rpath` linkage, and networkless checks across `PestoCore.framework`, `PestoImageDecoder.xpc`, and
/// `PestoControls.appex`.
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
        var decoderNetworkImport = false
        var decoderMissingCoreLink = false
        var decoderMissingCoreImport = false
        var decoderPrefixSpoofedRpath = false
        var decoderDsymCoreCopy = false
        var appDsymCoreCopy = false
        var omitControlsBundle = false
        var omitMediaHelperBundle = false
        var omitDecoderDsym = false
        var omitAllDsymsDir = false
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

    private func writeNmStub(in binDir: URL, options: Options) throws {
        let fwSymbol = options.frameworkNetworkSymbol
            ? "0000 T _$s9PestoCore18URLMetadataFetcherV"
            : "0000 T _$s9PestoCore9ClipModelC"
        let appDsymSymbol = options.appDsymCoreCopy
            ? "0000 T _$s9PestoCore9ClipModelC"
            : "0000 T _$s5Pesto4mainyyF"
        let decoderDsymSymbol = options.decoderDsymCoreCopy
            ? "0000 T _$s9PestoCore9ClipModelC"
            : "0000 T _$s17PestoImageDecoder4mainyyF"
        let controlsDsymSymbol = options.controlsNetworkSymbol
            ? "0000 T _$s19PestoCoreNetworking18URLMetadataFetcherC"
            : "0000 T _$s13PestoControls4mainyyF"
        // Require `-arch all` so universal x86_64+arm64 archives are never scanned for one slice only.
        let nmStub = """
        #!/bin/sh
        case " $* " in
            *" -arch all "*) ;;
            *) echo "stub nm: missing -arch all" >&2; exit 2 ;;
        esac
        for arg in "$@"; do last="$arg"; done
        case "$last" in
            */DWARF/Pesto) printf '%s\\n' '\(appDsymSymbol)' ;;
            */DWARF/PestoCore) printf '%s\\n' '\(fwSymbol)' ;;
            */DWARF/PestoImageDecoder) printf '%s\\n' '\(decoderDsymSymbol)' ;;
            */DWARF/PestoControls) printf '%s\\n' '\(controlsDsymSymbol)' ;;
            *PestoCore) printf '%s\\n' '\(fwSymbol)' ;;
            *) printf '%s\\n' '0000000100000000 T __mh_execute_header' ;;
        esac
        """
        try writeExecutable(nmStub, to: binDir.appendingPathComponent("nm"))
    }

    private func writeOtoolAndDyldStubs(in binDir: URL, options: Options) throws {
        let fwLib = options.frameworkNetworkLibrary
            ? "/System/Library/Frameworks/CFNetwork.framework/Versions/A/CFNetwork"
            : "/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation"
        let decoderLink = options.decoderMissingCoreLink
            ? "/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation"
            : "@rpath/PestoCore.framework/Versions/A/PestoCore"
        let decoderRpath = options.decoderPrefixSpoofedRpath
            ? "@executable_path/../../../../Frameworks/Wrong"
            : "@executable_path/../../../../Frameworks"
        let otoolStub = """
        #!/bin/sh
        case " $* " in
            *" -arch all "*) ;;
            *) echo "stub otool: missing -arch all" >&2; exit 2 ;;
        esac
        flag=""
        for arg in "$@"; do
            case "$arg" in
                -L|-l) flag="$arg" ;;
            esac
            target="$arg"
        done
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

        // Use a CFNetwork-only import (without NSURLSession in the symbol name) to prove library-origin matching works.
        let decoderImport = if options.decoderNetworkImport {
            "  0x0000 _CFHTTPMessageCreateEmpty (from CFNetwork)\n  0x0001 _$s9PestoCore9ClipModelCMa (from PestoCore)"
        } else if options.decoderMissingCoreImport {
            "  0x0000 _NSLog (from Foundation)"
        } else {
            "  0x0000 _$s9PestoCore9ClipModelCMa (from PestoCore)"
        }
        let dyldStub = """
        #!/bin/sh
        for arg in "$@"; do last="$arg"; done
        case "$last" in
            *PestoCore) printf '  0x0000 _NSLog (from Foundation)\\n' ;;
            *PestoImageDecoder) printf '%s\\n' '\(decoderImport)' ;;
            *) printf '  0x0000 _$s9PestoCore9ClipModelCMa (from PestoCore)\\n' ;;
        esac
        """
        try writeExecutable(dyldStub, to: binDir.appendingPathComponent("dyld_info"))
    }

    private func createNestedBundle(
        _ relativeBundle: String,
        executable: String,
        in fixture: Fixture,
        createDsym: Bool = true
    ) throws {
        let fileManager = FileManager.default
        let contents = fixture.app.appendingPathComponent(relativeBundle).appendingPathComponent("Contents")
        let macOSDir = contents.appendingPathComponent("MacOS")
        try fileManager.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        try Data("bin".utf8).write(to: macOSDir.appendingPathComponent(executable))
        try writeInfoPlist(executable: executable, to: contents)
        if createDsym {
            let bundleName = URL(fileURLWithPath: relativeBundle).lastPathComponent
            let dwarfDir = fixture.dsyms.appendingPathComponent("\(bundleName).dSYM/Contents/Resources/DWARF")
            try fileManager.createDirectory(at: dwarfDir, withIntermediateDirectories: true)
            try Data("dwarf".utf8).write(to: dwarfDir.appendingPathComponent(executable))
        }
    }

    private func makeFixture(_ options: Options = Options()) throws -> Fixture {
        let fileManager = FileManager.default
        let fixture = Fixture(root: fileManager.temporaryDirectory
            .appendingPathComponent("macos-size-\(UUID().uuidString)"))
        let macOSDir = fixture.app.appendingPathComponent("Contents/MacOS")
        let frameworkDir = fixture.app.appendingPathComponent("Contents/Frameworks/PestoCore.framework/Versions/A")
        let appDsymDir = fixture.dsyms.appendingPathComponent("Pesto.app.dSYM/Contents/Resources/DWARF")
        let fwDsymDir = fixture.dsyms.appendingPathComponent("PestoCore.framework.dSYM/Contents/Resources/DWARF")

        for dir in [macOSDir, frameworkDir, appDsymDir, fwDsymDir, fixture.bin] {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try Data("app".utf8).write(to: macOSDir.appendingPathComponent("Pesto"))
        try Data("fw".utf8).write(to: frameworkDir.appendingPathComponent("PestoCore"))
        try Data("dwarf".utf8).write(to: appDsymDir.appendingPathComponent("Pesto"))
        try Data("dwarf".utf8).write(to: fwDsymDir.appendingPathComponent("PestoCore"))

        if !options.omitMediaHelperBundle {
            try createNestedBundle(
                "Contents/XPCServices/PestoMediaHelper.xpc",
                executable: "PestoMediaHelper",
                in: fixture
            )
        }
        try createNestedBundle(
            "Contents/XPCServices/PestoImageDecoder.xpc",
            executable: "PestoImageDecoder",
            in: fixture,
            createDsym: !options.omitDecoderDsym
        )
        if !options.omitControlsBundle {
            try createNestedBundle("Contents/PlugIns/PestoControls.appex", executable: "PestoControls", in: fixture)
        }
        if options.duplicateFramework {
            let nested = fixture.app
                .appendingPathComponent(
                    "Contents/XPCServices/PestoImageDecoder.xpc/Contents/Frameworks/PestoCore.framework"
                )
            try fileManager.createDirectory(at: nested, withIntermediateDirectories: true)
        }

        if options.omitAllDsymsDir {
            try? fileManager.removeItem(at: fixture.dsyms)
        }

        try writeNmStub(in: fixture.bin, options: options)
        try writeOtoolAndDyldStubs(in: fixture.bin, options: options)
        return fixture
    }

    private func run(on fixture: Fixture, budgetMB: String = "50") throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = SourceTree.repositoryRoot.appendingPathComponent("scripts/check-macos-size.sh")
        process.arguments = [fixture.app.path, budgetMB]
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

    @Test("network symbols or frameworks in PestoCore.framework fail the check")
    func whenFrameworkCarriesNetworkCode_thenCheckFails() throws {
        for (opts, expected) in [
            (Options(frameworkNetworkSymbol: true), "PestoCore.framework carries network symbols"),
            (Options(frameworkNetworkLibrary: true), "PestoCore.framework links a network framework")
        ] {
            let fixture = try makeFixture(opts)
            defer { try? FileManager.default.removeItem(at: fixture.root) }
            let result = try run(on: fixture)
            #expect(result.status == 1)
            #expect(result.output.contains(expected))
        }
    }

    @Test("network symbols in PestoControls.appex dSYM or dyld_info imports fail the check")
    func whenHelpersCarryNetworkCode_thenCheckFails() throws {
        for (opts, expected) in [
            (Options(controlsNetworkSymbol: true), "PestoControls.appex dSYM carries network symbols"),
            (Options(decoderNetworkImport: true), "PestoImageDecoder.xpc imports network symbols")
        ] {
            let fixture = try makeFixture(opts)
            defer { try? FileManager.default.removeItem(at: fixture.root) }
            let result = try run(on: fixture)
            #expect(result.status == 1)
            #expect(result.output.contains(expected))
        }
    }

    @Test("missing PestoCore link, missing PestoCore import, or prefix-spoofed LC_RPATH fail the check")
    func whenCoreLinkageIsBroken_thenCheckFails() throws {
        for (opts, expected) in [
            (Options(decoderMissingCoreLink: true), "does not link @rpath/PestoCore.framework"),
            (Options(decoderMissingCoreImport: true), "imports no symbols from PestoCore.framework"),
            (Options(decoderPrefixSpoofedRpath: true), "missing expected LC_RPATH")
        ] {
            let fixture = try makeFixture(opts)
            defer { try? FileManager.default.removeItem(at: fixture.root) }
            let result = try run(on: fixture)
            #expect(result.status == 1)
            #expect(result.output.contains(expected))
        }
    }

    @Test("defined PestoCore symbols in a stripped app or XPC dSYM fail the check")
    func whenDsymCarriesCoreCopy_thenCheckFails() throws {
        for opts in [Options(decoderDsymCoreCopy: true), Options(appDsymCoreCopy: true)] {
            let fixture = try makeFixture(opts)
            defer { try? FileManager.default.removeItem(at: fixture.root) }
            let result = try run(on: fixture)
            #expect(result.status == 1)
            #expect(result.output.contains("carries 1 PestoCore symbols of its own"))
        }
    }

    @Test("missing required bundles, missing archive dSYM, duplicate framework, or over-budget fail the check")
    func whenBundleStructureOrBudgetIsInvalid_thenCheckFails() throws {
        for (opts, expected) in [
            (Options(omitControlsBundle: true), "required bundle missing: Contents/PlugIns/PestoControls.appex"),
            (
                Options(omitMediaHelperBundle: true),
                "required bundle missing: Contents/XPCServices/PestoMediaHelper.xpc"
            ),
            (Options(omitDecoderDsym: true), "missing companion dSYM for PestoImageDecoder.xpc"),
            (Options(omitAllDsymsDir: true), "missing companion dSYM"),
            (Options(duplicateFramework: true), "expected PestoCore.framework once")
        ] {
            let fixture = try makeFixture(opts)
            defer { try? FileManager.default.removeItem(at: fixture.root) }
            let result = try run(on: fixture)
            #expect(result.status == 1)
            #expect(result.output.contains(expected))
        }

        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let over = try run(on: fixture, budgetMB: "0")
        #expect(over.status == 1)
        #expect(over.output.contains("over the 0 MB budget"))
    }
}
