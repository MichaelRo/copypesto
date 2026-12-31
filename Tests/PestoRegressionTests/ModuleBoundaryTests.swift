// SPDX-License-Identifier: MIT
import Foundation
import Testing

@Suite("Module boundaries and banned APIs")
struct ModuleBoundaryTests {
    private func codeLines(_ file: URL) throws -> [(number: Int, line: String)] {
        try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated()
            .filter { !$0.element.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .map { ($0.offset + 1, $0.element) }
    }

    private func offenders(in files: [URL], matching pattern: String, except allowed: Set<String> = []) throws
        -> [String]
    {
        let expression = try NSRegularExpression(pattern: pattern)
        var found: [String] = []
        for file in files where !allowed.contains(SourceTree.relativePath(file)) {
            for (number, line) in try codeLines(file)
                where expression.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
            {
                found.append("\(SourceTree.relativePath(file)):\(number)")
            }
        }
        return found
    }

    @Test("no raw NSHostingView: SafeHostingView is the only one (a raw one crashes on macOS 26)")
    func noRawHostingView() throws {
        let files = try SourceTree.everySwiftFile()
        let found = try offenders(
            in: files,
            matching: #"NSHostingView\s*[<(]"#,
            except: ["Sources/Shared/Components/SafeHostingView.swift"]
        )
        #expect(found.isEmpty, "use SafeHostingView(pesto:): \(found)")
    }

    @Test("Shared does not import PestoCore or PestoExtensionCore: it sits below Core and Features")
    func sharedImportsNothingAbove() throws {
        let files = try SourceTree.swiftFiles(in: "Shared", minimum: 15)
        let found = try offenders(
            in: files, matching: #"^\s*(@preconcurrency\s+|@_exported\s+)?import\s+(\w+\s+)?Pesto(Extension)?Core\b"#
        )
        #expect(found.isEmpty, "Shared may not import Core or ExtensionCore: \(found)")
    }

    @Test("Core and ExtensionCore never import SwiftUI, in any spelling")
    func coreDoesNotImportSwiftUI() throws {
        let files = try SourceTree.swiftFiles(in: "Core", minimum: 120)
            + SourceTree.swiftFiles(in: "ExtensionCore", minimum: 20)
        let found = try offenders(
            in: files, matching: #"^\s*(@preconcurrency\s+|@_exported\s+)?import\s+(\w+\s+)?SwiftUI\b"#
        )
        #expect(found.isEmpty, "Core and ExtensionCore may not import SwiftUI: \(found)")
    }

    @Test("Pesto.yml packages are the three the app is allowed to depend on")
    func packagesAreAllowlisted() throws {
        let project = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent("Pesto.yml"),
            encoding: .utf8
        )
        let block = try #require(project.components(separatedBy: "\npackages:\n").dropFirst().first?
            .components(separatedBy: "\ntargets:").first)
        let names = block.components(separatedBy: "\n")
            .filter { $0.hasPrefix("  ") && !$0.hasPrefix("    ") && $0.hasSuffix(":") }
            .map { $0.trimmingCharacters(in: .whitespaces).dropLast() }
            .map(String.init)
        #expect(Set(names) == ["PestoCore", "SnapshotTesting", "Sparkle"], "packages: \(names)")
    }

    @Test("Package.swift declares no third-party dependencies and Pesto.resolved pins only the allowlisted packages")
    func packageDependenciesAreAllowlisted() throws {
        let manifest = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent("Package.swift"),
            encoding: .utf8
        )
        let codeLines = manifest.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        let packageCalls = codeLines.filter { $0.contains(".package(") }
        #expect(packageCalls.isEmpty, "Package.swift must declare no third-party dependencies: \(packageCalls)")

        let resolvedData = try Data(contentsOf: SourceTree.repositoryRoot.appendingPathComponent("Pesto.resolved"))
        let json = try #require(try JSONSerialization.jsonObject(with: resolvedData) as? [String: Any])
        let pins = try #require(json["pins"] as? [[String: Any]])
        let identities = Set(pins.compactMap { $0["identity"] as? String })
        let allowed: Set = [
            "sparkle", "swift-custom-dump", "swift-issue-reporting", "swift-snapshot-testing", "swift-syntax"
        ]
        #expect(identities == allowed, "unexpected resolved package pins: \(identities)")

        let ci = try String(
            contentsOf: SourceTree.repositoryRoot.appendingPathComponent(".github/workflows/ci.yml"),
            encoding: .utf8
        )
        #expect(
            ci.contains(#"\b(import|@import)\s+$sdk""#),
            "CI analytics grep should match module prefixes like FirebaseAnalytics without a trailing word boundary"
        )
    }

    @Test("no analytics SDK is named in the build files")
    func noAnalyticsInBuildFiles() throws {
        let forbidden = [
            "Sentry", "Mixpanel", "Amplitude", "Bugsnag", "Crashlytics", "Firebase", "Datadog", "Segment",
            "GoogleAnalytics", "PostHog", "Heap"
        ]
        for name in ["Pesto.yml", "Package.swift"] {
            let text = try String(contentsOf: SourceTree.repositoryRoot.appendingPathComponent(name), encoding: .utf8)
            for word in forbidden {
                #expect(!text.contains(word), "\(name) mentions \(word)")
            }
        }
    }

    @Test("a view reaches app logic through AppState, never AppDelegate or ScriptingContext; only the intents may")
    func featuresDoNotReachIntoTheApp() throws {
        let files = try SourceTree.swiftFiles(in: "Features", minimum: 60)
        let found = try offenders(
            in: files, matching: #"\b(AppDelegate|ScriptingContext)\b"#, except: [
                "Sources/Features/Intents/OpenShelfIntent.swift",
                "Sources/Features/Intents/HideClipContentsIntent.swift",
                "Sources/Features/Intents/PasteFromPestoIntent.swift"
            ]
        )
        #expect(found.isEmpty, "these views reach past AppState: \(found)")
    }

    @Test("a card is dragged only through shelf-level registerDragProvider gated by concealment.allowsDrag (P1-1)")
    func cardDragIsGated() throws {
        let card = try String(
            contentsOf: SourceTree.sources.appendingPathComponent("Features/Grid/ClipboardCard.swift"), encoding: .utf8
        )
        let drag = try String(
            contentsOf: SourceTree.sources.appendingPathComponent("Features/Grid/ClipboardCard+Drag.swift"),
            encoding: .utf8
        )
        #expect(card.contains("registerDragProvider()"))
        #expect(!card.contains("onDrag"), "onDrag must not bypass registerDragProvider")
        #expect(!card.contains("beginDraggingSession"), "dragging sessions must go through registerDragProvider")
        #expect(!card.contains("CardDragAnchor"), "per-card CardDragAnchor NSViews must not return (P1-1)")
        #expect(drag.contains("concealment.allowsDrag"))
        #expect(drag.contains("registerProvider("))
        #expect(drag.contains("isAllowed: { allowed }"))
    }

    @Test("a file card never asks the file system while it draws")
    func fileCardsDoNotStatInBody() throws {
        for name in [
            "Features/Grid/FileCardBody.swift", "Features/Grid/ClipboardCard.swift",
            "Features/Grid/ClipboardCard+Parts.swift"
        ] {
            let source = try String(contentsOf: SourceTree.sources.appendingPathComponent(name), encoding: .utf8)
            #expect(!source.contains("FileClip.missing(in:"), "\(name) checks files on the main thread")
        }
        let body = try String(
            contentsOf: SourceTree.sources.appendingPathComponent("Features/Grid/FileCardBody.swift"), encoding: .utf8
        )
        #expect(!body.contains("fileExists"), "FileCardBody stats files itself")
    }
}
