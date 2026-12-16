// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SnapshotTesting
import SwiftUI
import XCTest
@testable import Pesto

/// Review Your Setup on the Mac (ADR 0125): with Worth a look, and all set. Baselines are OS-specific (see
/// `ClipboardCardTests`).
@MainActor
final class SetupReviewSheetTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func snapshot(
        _ review: SetupReview, scheme: ColorScheme,
        file: StaticString = #filePath, testName: String = #function, line: UInt = #line
    ) {
        let root = SetupReviewSheet(review: review, openInSettings: { _, _ in }, close: { _ in })
            .environment(AppState())
            .defaultAppStorage(AppDefaults.store)
            .background(scheme == .dark ? Color(white: 0.16) : Color(white: 0.96))
            .environment(\.colorScheme, scheme)
        let controller = NSHostingController(rootView: root.inBrandAccent())
        controller.view.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        withSnapshotTesting(record: .missing) {
            assertSnapshot(
                of: controller, as: .image(size: CGSize(width: 500, height: 640)),
                file: file, testName: testName, line: line
            )
        }
    }

    private var worthALook: SetupReview {
        var facts = SetupFacts.settled
        facts.keepsRemoteCopies = false
        facts.linkPreviews = false
        facts.linksCopied = SetupFacts.Count(total: 12, days: 4)
        facts.launchesAtLogin = false
        var evidence = UsageEvidence()
        for day in 0..<5 {
            evidence.record(.remoteCopySkipped, at: now.addingTimeInterval(Double(-day) * 86_400))
        }
        return SetupReview(platform: .mac, facts: facts, evidence: evidence, now: now)
    }

    func test_worthALook_light() {
        snapshot(worthALook, scheme: .light)
    }

    func test_allSet_dark() {
        snapshot(SetupReview(platform: .mac, facts: .settled, evidence: UsageEvidence(), now: now), scheme: .dark)
    }
}
