// SPDX-License-Identifier: MIT
#if DEBUG || PESTO_TEST_HOOKS
import Foundation
import PestoExtensionCore
import PestoMobileUI
import SwiftUI
import Testing
import UIKit
@testable import PestoMobile

/// Investigates fast collection switching in `KeyboardRootView` between a large collection (300 clips) and short
/// collections (2 clips / 1 clip) — both at rest and mid-scroll — inspecting live `UIScrollView` / `CALayer` state and
/// rendered window pixels in the trailing empty zone where shorter collections must show zero phantom cards.
@Suite("Keyboard fast collection switch & short-collection phantom-card diagnostic")
@MainActor
struct KeyboardCollectionSwitchTests {
    private static let largeID = UUID(uuidString: "5E3D0A52-0000-4000-AA00-000000000001") ?? UUID()
    private static let tinyID = UUID(uuidString: "5E3D0A52-0000-4000-AA00-000000000002") ?? UUID()
    private static let singleID = UUID(uuidString: "5E3D0A52-0000-4000-AA00-000000000003") ?? UUID()
    private static let outputDir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent(".build/keyboard-renders/collection-switch", isDirectory: true)

    private struct SwitchStep {
        let name: String
        let target: KeyboardMenu.Chip
        let animated: Bool
    }

    private struct SwitchDiagnostic {
        let step: String
        let elapsedMs: Double
        let shelfScrollViewCount: Int
        let maxContentWidth: CGFloat
        let minContentWidth: CGFloat
        let maxContentOffsetX: CGFloat
        let trailingPixelDiffPct: Double
    }

    private static func makeFixtureMenu() -> KeyboardMenu {
        var entries: [QuickInsertEntry] = []
        entries.reserveCapacity(300)
        let now = Date.now
        for idx in 0..<300 {
            let kind: ClipboardType = switch idx % 5 {
            case 0: .text
            case 1: .code
            case 2: .url
            case 3: .color
            default: .text
            }
            let text = switch kind {
            case .code: "func clip_\(idx)(x: Int) -> Int { return x * \(idx + 1) }"
            case .url: "https://copypesto.net/docs/item-\(idx)"
            case .color: String(format: "#%02X%02X%02X", (idx * 37) % 256, (idx * 73) % 256, (idx * 19) % 256)
            default: "Clip #\(idx): Quick note about basil, garlic, olive oil, and pine nuts for batch \(idx)."
            }
            entries.append(QuickInsertEntry(
                id: UUID(),
                section: idx < 12 ? .pinned : .recent,
                kind: kind,
                title: "Item #\(idx)",
                text: text,
                expandsOnInsert: false,
                date: now.addingTimeInterval(TimeInterval(-idx * 60))
            ))
        }
        let set = QuickInsertSet(
            createdAt: now,
            entries: entries,
            collections: [
                QuickInsertCollection(
                    id: largeID, name: "Large", symbolName: "tray.full", color: "#317CB3",
                    entryIDs: Array(entries.prefix(180).map(\.id))
                ),
                QuickInsertCollection(
                    id: tinyID, name: "Tiny", symbolName: "star.fill", color: "#D97706",
                    entryIDs: [entries[50].id, entries[51].id]
                ),
                QuickInsertCollection(
                    id: singleID, name: "Single", symbolName: "bolt.fill", color: "#8A62AD",
                    entryIDs: [entries[75].id]
                )
            ]
        )
        return KeyboardMenu(hasFullAccess: true, now: now) { set }
    }

    private static func shelfScrollViews(in root: UIView) -> [UIScrollView] {
        var found: [UIScrollView] = []
        func walk(_ view: UIView) {
            if let sv = view as? UIScrollView, sv.frame.height > 60 { found.append(sv) }
            for sub in view.subviews {
                walk(sub)
            }
        }
        walk(root)
        return found
    }

    private static func snapshot(_ window: UIWindow, afterScreenUpdates: Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: afterScreenUpdates)
        }
    }

    private static func trailingZoneDiffPercent(candidate: UIImage, baseline: UIImage) -> Double {
        guard let cgA = candidate.cgImage, let cgB = baseline.cgImage,
              cgA.width == cgB.width, cgA.height == cgB.height else { return -1 }
        let width = cgA.width
        let height = cgA.height
        let bytesPerRow = width * 4
        var bufA = [UInt8](repeating: 0, count: height * bytesPerRow)
        var bufB = [UInt8](repeating: 0, count: height * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctxA = CGContext(
            data: &bufA, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: bytesPerRow, space: colorSpace, bitmapInfo: bitmapInfo
        ),
            let ctxB = CGContext(
                data: &bufB, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: bytesPerRow, space: colorSpace, bitmapInfo: bitmapInfo
            ) else { return -1 }
        ctxA.draw(cgA, in: CGRect(x: 0, y: 0, width: width, height: height))
        ctxB.draw(cgB, in: CGRect(x: 0, y: 0, width: width, height: height))

        let xStart = Int(Double(width) * 0.52)
        let xEnd = Int(Double(width) * 0.96)
        let yStart = Int(Double(height) * 0.18)
        let yEnd = Int(Double(height) * 0.78)
        var total = 0
        var differing = 0
        for y in yStart..<yEnd {
            for x in xStart..<xEnd {
                total += 1
                let idx = y * bytesPerRow + x * 4
                let dr = abs(Int(bufA[idx]) - Int(bufB[idx]))
                let dg = abs(Int(bufA[idx + 1]) - Int(bufB[idx + 1]))
                let db = abs(Int(bufA[idx + 2]) - Int(bufB[idx + 2]))
                if dr > 8 || dg > 8 || db > 8 { differing += 1 }
            }
        }
        return total > 0 ? (Double(differing) * 100.0 / Double(total)) : 0
    }

    private static func ms(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1000.0
            + Double(duration.components.attoseconds) / 1_000_000_000_000_000.0
    }

    private static func makeHostedWindow(
        model: KeyboardModel,
        scene: UIWindowScene
    )
    -> UIWindow {
        let keys = KeyboardKeys(insert: { _ in }, deleteBackward: {}, switchKeyboard: {}, relayout: {})
        let size = CGSize(width: 393, height: 260)
        let host = UIHostingController(rootView: KeyboardRootView(model: model, keys: keys, controller: nil))
        host.view.backgroundColor = .systemGroupedBackground
        host.safeAreaRegions = []
        host.traitOverrides.horizontalSizeClass = .compact
        host.traitOverrides.verticalSizeClass = .regular
        host.overrideUserInterfaceStyle = .light
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = host
        window.isHidden = false
        return window
    }

    private struct PhaseBaseline {
        let window: UIWindow
        let cleanTiny: UIImage
        let baselineWidth: CGFloat
    }

    private static func captureShortPhases(
        stepIdx: Int,
        step: SwitchStep,
        elapsedMs: Double,
        baseline: PhaseBaseline
    ) async throws
    -> (diagnostics: [SwitchDiagnostic], anomalies: Int) {
        let phases: [(String, Int)] = [
            ("t0_pres", 0), ("t8_f1", 8), ("t16_f2", 16), ("t33_f4", 33), ("t80_settle", 80)
        ]
        var results: [SwitchDiagnostic] = []
        var anomalies = 0
        for (phaseName, delayMs) in phases {
            if delayMs > 0 {
                try await Task.sleep(for: .milliseconds(delayMs))
                baseline.window.layoutIfNeeded()
            }
            let svs = shelfScrollViews(in: baseline.window)
            let img = snapshot(baseline.window, afterScreenUpdates: delayMs > 0)
            let diffPct = trailingZoneDiffPercent(candidate: img, baseline: baseline.cleanTiny)
            let diag = SwitchDiagnostic(
                step: "#\(stepIdx)-\(step.name)\(step.animated ? "-anim" : "")-\(phaseName)",
                elapsedMs: elapsedMs,
                shelfScrollViewCount: svs.count,
                maxContentWidth: svs.map(\.contentSize.width).max() ?? 0,
                minContentWidth: svs.map(\.contentSize.width).min() ?? 0,
                maxContentOffsetX: svs.map(\.contentOffset.x).max() ?? 0,
                trailingPixelDiffPct: diffPct
            )
            results.append(diag)
            if diffPct > 1.0 || svs.count > 1 || diag.maxContentWidth > baseline.baselineWidth + 40 {
                anomalies += 1
                RenderedImage.saveForReview(img, to: outputDir.appendingPathComponent("anomaly-\(diag.step).png"))
            }
        }
        return (results, anomalies)
    }

    private static func assertSettledClean(_ diagnostics: [SwitchDiagnostic], baselineWidth: CGFloat) {
        for diag in diagnostics {
            #expect(diag.shelfScrollViewCount == 1, "Expected single reused UIScrollView at \(diag.step)")
        }
        let postCommitAnomalies = diagnostics.filter { diag in
            !diag.step.hasSuffix("-t0_pres") && (
                diag.trailingPixelDiffPct > 1.0
                    || diag.shelfScrollViewCount > 1
                    || diag.maxContentWidth > baselineWidth + 40
            )
        }
        #expect(
            postCommitAnomalies.isEmpty,
            "Expected zero post-commit phantom-card anomalies, got \(postCommitAnomalies.map(\.step))"
        )
        let settled = diagnostics.filter { $0.step.hasSuffix("-t80_settle") && !$0.step.contains("-anim-") }
        #expect(!settled.isEmpty)
        for diag in settled {
            #expect(diag.shelfScrollViewCount == 1, "Expected 1 scroll view at settle (\(diag.step))")
            #expect(diag.maxContentWidth <= baselineWidth + 40, "Stale contentWidth at settle (\(diag.step))")
            #expect(diag.trailingPixelDiffPct <= 1.0, "Phantom trailing pixels at settle (\(diag.step))")
        }
    }

    private static let switchSequence: [SwitchStep] = [
        SwitchStep(name: "All", target: .all, animated: false),
        SwitchStep(name: "Tiny", target: .collection(tinyID), animated: false),
        SwitchStep(name: "Large", target: .collection(largeID), animated: false),
        SwitchStep(name: "Single", target: .collection(singleID), animated: false),
        SwitchStep(name: "All", target: .all, animated: false),
        SwitchStep(name: "Tiny", target: .collection(tinyID), animated: true),
        SwitchStep(name: "All", target: .all, animated: false),
        SwitchStep(name: "Tiny", target: .collection(tinyID), animated: false)
    ]

    @Test("Rapid Large ↔ Tiny collection switching & mid-scroll switch diagnostic")
    func whenRapidlySwitchingBetweenLargeAndSmallCollections_thenMetricsAndPhantomFramesAreDiagnosed() async throws {
        try FileManager.default.createDirectory(at: Self.outputDir, withIntermediateDirectories: true)
        let scene = try await HostedScene.scene()
        let model = KeyboardModel()
        model.menu = Self.makeFixtureMenu()
        let window = Self.makeHostedWindow(model: model, scene: scene)
        defer { window.isHidden = true }

        model.benchSelectedChip = .collection(Self.tinyID)
        for _ in 0..<8 {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(25))
        }
        let cleanTiny = Self.snapshot(window, afterScreenUpdates: true)
        let baselineWidth = Self.shelfScrollViews(in: window).map(\.contentSize.width).max() ?? 0
        var diagnostics: [SwitchDiagnostic] = []
        var switchTimesMs: [Double] = []
        var phantomDetections = 0
        let clock = ContinuousClock()

        for (idx, step) in Self.switchSequence.enumerated() {
            let start = clock.now
            if step.animated {
                withAnimation(.easeInOut(duration: 0.25)) { model.benchSelectedChip = step.target }
            } else {
                model.benchSelectedChip = step.target
            }
            window.layoutIfNeeded()
            let elapsed = Self.ms(clock.now - start)
            switchTimesMs.append(elapsed)
            if step.target == .collection(Self.tinyID) || step.target == .collection(Self.singleID) {
                let baseline = PhaseBaseline(window: window, cleanTiny: cleanTiny, baselineWidth: baselineWidth)
                let captured = try await Self.captureShortPhases(
                    stepIdx: idx, step: step, elapsedMs: elapsed, baseline: baseline
                )
                diagnostics.append(contentsOf: captured.diagnostics)
                phantomDetections += captured.anomalies
            } else {
                try await Task.sleep(for: .milliseconds(30))
                window.layoutIfNeeded()
                if let sv = Self.shelfScrollViews(in: window).first, sv.contentSize.width > sv.bounds.width + 200 {
                    let targetX = min(sv.contentSize.width - sv.bounds.width, 1800)
                    sv.setContentOffset(CGPoint(x: targetX, y: 0), animated: true)
                    window.layoutIfNeeded()
                }
            }
        }

        let sorted = switchTimesMs.sorted()
        NSLog(
            "KB_COLLECTION_SWITCH_BENCH baselineContentW=%d switch_p50=%.2fms switch_max=%.2fms anomalies=%d",
            Int(baselineWidth), sorted[sorted.count / 2], sorted.last ?? 0, phantomDetections
        )
        #expect(!diagnostics.isEmpty)
        Self.assertSettledClean(diagnostics, baselineWidth: baselineWidth)
    }
}
#endif
