// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SnapshotTesting
import SwiftUI
import XCTest
@testable import Pesto

/// Settings → Privacy → Learned from your choices (ADR 0090), empty and with one rule of each kind. Baselines are
/// OS-specific (see `ClipboardCardTests`).
@MainActor
final class LearnedRulesSettingsSnapshotTests: XCTestCase {
    private static var baselineCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }

    private let today = Date(timeIntervalSince1970: 1_796_212_800)

    private func store(_ rules: [LearnedSensitivityRule]) -> LearnedRuleStore {
        let store = LearnedRuleStore(
            fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("learned-rules-snapshot-\(UUID().uuidString)")
                .appendingPathComponent("rules.sealed"),
            isEnabled: { true }
        )
        store.apply(LearnedRuleChange(added: rules, removed: []))
        store.waitForWrites()
        return store
    }

    private func snapshot(
        _ store: LearnedRuleStore, height: CGFloat, file: StaticString = #filePath, testName: String = #function,
        line: UInt = #line
    ) {
        let today = today
        let root = Form {
            LearnedRulesSettings(storeOverride: store, calendar: Self.baselineCalendar, now: { today })
        }
        .formStyle(.grouped)
        .environment(AppState())
        .defaultAppStorage(AppDefaults.store)
        .frame(width: 560, height: height)
        .environment(\.colorScheme, .dark)
        .environment(\.locale, Locale(identifier: "en_US"))
        let controller = NSHostingController(rootView: root.inBrandAccent())
        controller.view.appearance = NSAppearance(named: .darkAqua)
        withSnapshotTesting(record: .missing) {
            assertSnapshot(
                of: controller, as: .image(size: CGSize(width: 560, height: height)), file: file,
                testName: testName, line: line
            )
        }
    }

    func test_learnedRules_empty() {
        snapshot(store([]), height: 150)
    }

    func test_learnedRules_oneOfEachKind() {
        let day: TimeInterval = 86_400
        snapshot(store([
            LearnedSensitivityRule(
                kind: .coverHost, key: "casino.example", learnedAt: today - 9 * day, sourceAppName: "Safari"
            ),
            LearnedSensitivityRule(kind: .showHost, key: "sussex.example", learnedAt: today - 6 * day),
            LearnedSensitivityRule(
                kind: .secretValue, key: "0a1b", learnedAt: today - 2 * day, sourceAppName: "Terminal"
            ),
            LearnedSensitivityRule(
                kind: .notSecretValue, key: "2c3d", learnedAt: today - day, sourceAppName: "Xcode"
            )
        ]), height: 260)
    }
}
