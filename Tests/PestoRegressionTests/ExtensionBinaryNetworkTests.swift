// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// iOS extensions (`PestoAutoFill`, `PestoShare`, `PestoWidget`, `PestoKeyboard`) link the lean
/// `PestoExtensionCoreFramework` (and `PestoControls` links `PestoCoreMacFramework`), never `PestoCoreNetworking`.
/// Proving "no network code" requires inspecting the built binary/object symbols of both `PestoExtensionCore` and
/// `PestoCore`, not just source text.
@Suite("Extension Core binary carries no network symbols")
struct ExtensionBinaryNetworkTests {
    private static let forbiddenSymbolFragments = [
        "URLMetadataFetcher",
        "LinkPreviewLoader",
        "RemoteGIFFetcher",
        "BoundedDownload",
        "LPMetadataProvider",
        "NSURLSession",
        "NSURLConnection",
        "nw_connection_",
        "URLSession"
    ]

    private static let macExtensionTargets = [
        "PestoImageDecoder",
        "PestoControls"
    ]

    private static let iosExtensionTargets = [
        "PestoShare",
        "PestoAutoFill",
        "PestoKeyboard",
        "PestoWidget"
    ]

    private static var extensionTargets: [String] {
        macExtensionTargets + iosExtensionTargets
    }

    private static func objectFiles(named moduleName: String) throws -> [URL] {
        let buildRoot = SourceTree.repositoryRoot.appendingPathComponent(".build")
        let candidates = [
            buildRoot.appendingPathComponent("out/Products/Debug/\(moduleName).o"),
            buildRoot.appendingPathComponent("arm64-apple-macosx/debug/\(moduleName).o")
        ]
        for candidate in candidates where FileManager.default.fileExists(atPath: candidate.path) {
            return [candidate]
        }

        let dirCandidates = [
            buildRoot.appendingPathComponent("out/Intermediates.noindex/\(moduleName).build"),
            buildRoot.appendingPathComponent("arm64-apple-macosx/debug/\(moduleName).build")
        ]
        for dir in dirCandidates where FileManager.default.fileExists(atPath: dir.path) {
            if let enumerator = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) {
                let objs = enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "o" }
                if !objs.isEmpty { return objs }
            }
        }
        Issue.record("could not locate built \(moduleName).o under \(buildRoot.path)")
        return []
    }

    private static func runNM(arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nm")
        process.arguments = arguments
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        try process.run()
        let outData = stdout.fileHandleForReading.readDataToEndOfFile()
        let errData = stderr.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        #expect(
            process.terminationStatus == 0,
            "nm failed (\(process.terminationStatus)): \(String(bytes: errData, encoding: .utf8) ?? "")"
        )
        return String(bytes: outData, encoding: .utf8) ?? ""
    }

    @Test(
        "built PestoExtensionCore and PestoCore objects contain no link-preview or URLSession symbols",
        arguments: ["PestoExtensionCore", "PestoCore"]
    )
    func whenInspectingBuiltCore_thenNoNetworkSymbolsPresent(moduleName: String) throws {
        let objects = try Self.objectFiles(named: moduleName)
        #expect(!objects.isEmpty, "expected at least one \(moduleName) object file")

        let allSymbols = try Self.runNM(arguments: objects.map(\.path))
        let symbolLines = allSymbols.components(separatedBy: "\n").filter { !$0.isEmpty }
        #expect(symbolLines.count > 100, "nm returned too few symbols for \(moduleName) (\(symbolLines.count))")

        let undefinedSymbols = try Self.runNM(arguments: ["-u"] + objects.map(\.path))
        let combined = allSymbols + "\n" + undefinedSymbols

        var hits: [String] = []
        for fragment in Self.forbiddenSymbolFragments where combined.contains(fragment) {
            hits.append(fragment)
        }
        #expect(hits.isEmpty, "built \(moduleName) contains forbidden network symbols: \(hits)")
    }

    private static func targetBlock(named target: String, in targetsSection: String) throws -> String {
        let marker = "\n  \(target):\n"
        let afterTarget = try #require(
            ("\n" + targetsSection).components(separatedBy: marker).dropFirst().first,
            "missing target \(target) in Pesto.yml"
        )
        let nextTargetPattern = try NSRegularExpression(pattern: #"\n  [A-Za-z]"#)
        let nsAfter = afterTarget as NSString
        let nextRange = nextTargetPattern.firstMatch(
            in: afterTarget,
            range: NSRange(location: 0, length: nsAfter.length)
        )?.range
        return nextRange.map { nsAfter.substring(to: $0.location) } ?? afterTarget
    }

    @Test("when inspecting Pesto.yml, extension targets depend on the slim Core and never PestoCoreNetworking")
    func whenInspectingPestoYml_thenExtensionsLinkSlimCoreOnly() throws {
        let project = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent("Pesto.yml"),
            encoding: .utf8
        )
        let targetsSection = try #require(
            project.components(separatedBy: "\ntargets:\n").dropFirst().first?
                .components(separatedBy: "\nschemes:").first
        )

        for target in Self.extensionTargets {
            let targetBlock = try Self.targetBlock(named: target, in: targetsSection)
            let expectedFramework = Self.macExtensionTargets.contains(target)
                ? "PestoCoreMacFramework"
                : "PestoExtensionCoreFramework"
            #expect(
                targetBlock.contains("target: \(expectedFramework)\n        embed: false"),
                "\(target) must link \(expectedFramework) with embed: false so the host app embeds Core once"
            )
            if !Self.macExtensionTargets.contains(target) {
                #expect(
                    !targetBlock.contains("target: PestoCoreFramework"),
                    "\(target) must link lean PestoExtensionCoreFramework alone, never full PestoCoreFramework"
                )
            }
            #expect(
                !targetBlock.contains("path: Sources/Core\n"),
                "\(target) must not compile Core's sources into itself"
            )
            #expect(
                !targetBlock.contains("PestoCoreNetworking"),
                "\(target) must not depend on PestoCoreNetworking"
            )
        }

        for frameworkTarget in [
            "PestoCoreMacFramework", "PestoCoreFramework", "PestoExtensionCoreFramework", "PestoMobileUIFramework"
        ] {
            let targetBlock = try Self.targetBlock(named: frameworkTarget, in: targetsSection)
            #expect(
                !targetBlock.contains("CoreNetworking"),
                "\(frameworkTarget) must not depend on or compile CoreNetworking"
            )
        }
    }

    @Test("when scanning extension sources, none import PestoCoreNetworking")
    func whenScanningExtensionSources_thenNoneImportNetworking() throws {
        let files = try SourceTree.swiftFiles(in: "ImageDecoder", minimum: 1)
            + SourceTree.swiftFiles(in: "ExtensionCore", minimum: 100)
            + SourceTree.swiftFiles(in: "Widget", minimum: 10)
            + SourceTree.swiftFiles(in: "Controls", minimum: 1)
            + SourceTree.swiftFiles(in: "MobileShare", minimum: 3)
            + SourceTree.swiftFiles(in: "MobileAutoFill", minimum: 2)
            + SourceTree.swiftFiles(in: "MobileKeyboard", minimum: 4)
            + SourceTree.swiftFiles(in: "MobileShared", minimum: 4)
            + SourceTree.swiftFiles(in: "MobileWidget", minimum: 2)
        var offenders: [String] = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            if text.range(of: #"\bPestoCoreNetworking\b"#, options: .regularExpression) != nil {
                offenders.append(SourceTree.relativePath(file))
            }
        }
        #expect(offenders.isEmpty, "extension sources must not reference PestoCoreNetworking: \(offenders)")
    }

    private struct ScanFolder {
        let name: String
        let minimum: Int
        let allowsAVFoundation: Bool
    }

    @Test("when scanning PestoExtensionCore and iOS extension sources, none import heavy app-only frameworks (K1)")
    func whenScanningExtensionCore_thenNoHeavyFrameworkImports() throws {
        let alwaysForbidden: Set = [
            "SwiftData", "CoreData", "Vision", "NaturalLanguage",
            "LocalAuthentication", "CoreSpotlight", "SQLite3", "PDFKit", "CoreText"
        ]
        let folders = [
            ScanFolder(name: "ExtensionCore", minimum: 100, allowsAVFoundation: false),
            ScanFolder(name: "MobileShared", minimum: 4, allowsAVFoundation: false),
            ScanFolder(name: "MobileAutoFill", minimum: 2, allowsAVFoundation: false),
            ScanFolder(name: "MobileKeyboard", minimum: 4, allowsAVFoundation: false),
            ScanFolder(name: "MobileWidget", minimum: 2, allowsAVFoundation: false),
            ScanFolder(name: "Widget", minimum: 10, allowsAVFoundation: false),
            ScanFolder(name: "MobileShare", minimum: 3, allowsAVFoundation: true)
        ]
        let importRegex = try NSRegularExpression(
            pattern: #"^\s*(?:@\w+\s+)*(?:(?:public|package|internal|fileprivate|private)\s+)?import\s+([A-Za-z_]\w*)"#
        )
        var offenders: [String] = []
        for folder in folders {
            let files = try SourceTree.swiftFiles(in: folder.name, minimum: folder.minimum)
            let forbidden = folder.allowsAVFoundation ? alwaysForbidden : alwaysForbidden.union(["AVFoundation"])
            for file in files {
                let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
                for line in lines {
                    let nsLine = line as NSString
                    guard let match = importRegex.firstMatch(
                        in: line, range: NSRange(location: 0, length: nsLine.length)
                    ) else { continue }
                    let module = nsLine.substring(with: match.range(at: 1))
                    if forbidden.contains(module) {
                        offenders.append("\(SourceTree.relativePath(file)): import \(module)")
                    }
                }
            }
        }
        #expect(offenders.isEmpty, "extensions must not import heavy frameworks: \(offenders)")
    }
}
