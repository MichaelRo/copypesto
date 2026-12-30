// SPDX-License-Identifier: MIT
import Foundation
import Testing

@Suite("Demo-only code")
struct DemoOnlyCodeTests {
    private let files = [
        "Sources/Core/Seeding/LunchRushSeed.swift",
        "Sources/Core/Seeding/LunchRushMedia.swift",
        "Sources/Core/Runtime/SampleClipFile.swift",
        "Sources/Core/Runtime/ShowcaseArt.swift",
        "Sources/Core/Runtime/ShowcaseArt+Basil.swift",
        "Sources/Core/Runtime/ShowcaseArt+BoardingPass.swift",
        "Sources/Core/Runtime/ShowcaseArt+Jar.swift",
        "Sources/Mobile/MobileSeed.swift",
        "Sources/Mobile/MobileSeedArt.swift",
        "Sources/Core/Storage/MarketingSeed.swift",
        "Sources/Core/Storage/MarketingSeed+Install.swift",
        "Sources/Core/Storage/MarketingSourceApp.swift",
        "Sources/Core/Storage/MarketingPicture.swift",
        "Sources/Core/Storage/TeaserDevicesSeed.swift",
        "Sources/Core/Storage/TeaserDevicesSeed+Install.swift",
        "Sources/Mobile/UITestLayout.swift",
        "Sources/Features/Marketing/MarketingPage.swift",
        "Sources/Core/Storage/Sync/SyncUITestSeed.swift",
        "Sources/ExtensionCore/Crypto/QuickInsert/KeyboardBenchSandbox.swift",
        "Sources/Mobile/KeyboardBenchHarness.swift",
        "Sources/MobileKeyboard/KeyboardViewController+Bench.swift",
        "Sources/Core/Storage/RealisticSeed.swift",
        "Sources/Core/Storage/RealisticSeed+Install.swift",
        "Sources/Core/Storage/RealisticSeed+Payloads.swift",
        "Sources/Core/Storage/RealisticSeedArt.swift"
    ]

    private let callers = [
        "Sources/App/AppDelegate+UITest.swift",
        "Sources/Core/Seeding/SeedFixtures.swift",
        "Sources/App/AppDelegate+MarketingBackdrop.swift",
        "Sources/Mobile/MobileAppState.swift"
    ]

    private func text(_ path: String) throws -> String {
        try String(contentsOf: SourceTree.repositoryRoot.appendingPathComponent(path), encoding: .utf8)
    }

    /// Files also needed by `-configuration Profile` physical-device benchmarks (`PESTO_TEST_HOOKS` is unset in
    /// Release).
    private let profileBenchFiles: Set<String> = [
        "Sources/Core/Runtime/ShowcaseArt.swift",
        "Sources/Mobile/MobileSeed.swift",
        "Sources/Mobile/MobileSeedArt.swift",
        "Sources/ExtensionCore/Crypto/QuickInsert/KeyboardBenchSandbox.swift",
        "Sources/Mobile/KeyboardBenchHarness.swift",
        "Sources/MobileKeyboard/KeyboardViewController+Bench.swift",
        "Sources/Core/Storage/RealisticSeed.swift",
        "Sources/Core/Storage/RealisticSeed+Install.swift",
        "Sources/Core/Storage/RealisticSeed+Payloads.swift",
        "Sources/Core/Storage/RealisticSeedArt.swift"
    ]

    @Test("the demo video's clips and drawings are compiled out of a Release build, so the disk image has none")
    func whenReleaseIsBuilt_thenTheDemoVideoCodeIsNotInIt() throws {
        for path in files {
            let lines = try text(path).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            #expect(lines.first?.hasPrefix("// SPDX-License-Identifier") == true, "\(path)")
            let guardLine = lines.dropFirst().first
            let allowed = profileBenchFiles.contains(path)
                ? ["#if DEBUG", "#if DEBUG || PESTO_TEST_HOOKS"]
                : ["#if DEBUG"]
            let expectedDesc = allowed.joined(separator: " or ")
            #expect(guardLine.map(allowed.contains) == true, "\(path) must start with \(expectedDesc)")
            #expect(lines.last(where: { !$0.isEmpty }) == "#endif", "\(path) must end with #endif")
        }
    }

    @Test("what calls the demo video's seed is compiled out with it")
    func whenReleaseIsBuilt_thenNoCallerIsLeftBehind() throws {
        for path in callers {
            let source = try text(path)
            let use = try #require(
                source.range(of: "seedLunchRush()")
                    ?? source.range(of: "LunchRushSeed.captures()")
                    ?? source.range(of: "TeaserDevicesSeed"),
                "\(path)"
            )
            let before = source[..<use.lowerBound]
            let opened = before.components(separatedBy: "#if DEBUG").count - 1
            let closed = before.components(separatedBy: "#endif").count - 1
            #expect(opened > closed, "\(path) calls the demo seed outside #if DEBUG")
        }
    }

    @Test("the switch that hands sample clips to the real keyboard is not in a Release build")
    func whenReleaseIsBuilt_thenTheCaptureSwitchIsNotInIt() throws {
        let source = try text("Sources/Mobile/QuickInsertTarget.swift")
        let use = try #require(source.range(of: "PESTO_UITEST_REAL_KEYBOARD"))
        let before = source[..<use.lowerBound]
        let opened = before.components(separatedBy: "#if DEBUG").count - 1
        let closed = before.components(separatedBy: "#endif").count - 1
        #expect(opened > closed)
    }
}
