// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SnapshotTesting
import SwiftData
import SwiftUI
import XCTest
@testable import Pesto

/// Snapshot tests for `CollectionChip` — covers the chip strip variants used
/// in the overlay's command bar, including the inline "+" chip introduced in
/// 13cf06d. Baselines under __Snapshots__/CollectionChipTests/.
@MainActor
final class CollectionChipTests: XCTestCase {
    private func snapshotChip(
        _ chip: some View,
        size: CGSize = CGSize(width: 160, height: 36),
        named name: String? = nil,
        colorScheme: ColorScheme = .dark,
        file: StaticString = #filePath,
        testName: String = #function,
        line: UInt = #line
    ) {
        let ground = Color(hex: AppTheme.basil.groundHex(dark: colorScheme == .dark)) ?? .black
        let root = chip
            .environment(\.colorScheme, colorScheme)
            .preferredColorScheme(colorScheme)
            .padding(8)
            .frame(width: size.width, height: size.height)
            .background(ground)
        let controller = NSHostingController(rootView: root.inBrandAccent())
        controller.view.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        withSnapshotTesting(record: .missing) {
            assertSnapshot(
                of: controller,
                as: .image(size: size),
                named: name,
                file: file,
                testName: testName,
                line: line
            )
        }
    }

    func test_unselectedChip_systemSymbol() {
        snapshotChip(
            CollectionChip(name: "Snippets", symbolName: "doc.text", color: .blue, isSelected: false)
        )
    }

    func test_selectedChip_revealsName() {
        snapshotChip(
            CollectionChip(name: "Snippets", symbolName: "doc.text", color: .blue, isSelected: true)
        )
    }

    func test_emojiChip() {
        snapshotChip(
            CollectionChip(name: "Quotes", symbolName: "💬", color: .orange, isSelected: false)
        )
    }

    /// Regression guard for the inline "+" chip in CommandBarView (13cf06d).
    func test_inlineAddChip() {
        snapshotChip(
            CollectionChip(name: "New", symbolName: "plus", color: .secondary, isSelected: false)
        )
    }

    func test_unselectedChip_lightMode() {
        snapshotChip(
            CollectionChip(name: "Snippets", symbolName: "doc.text", color: .blue, isSelected: false),
            named: "light",
            colorScheme: .light
        )
    }

    func test_dropTargetedChip_lightAndDark() {
        for dark in [false, true] {
            snapshotChip(
                CollectionChip(
                    name: "Snippets", symbolName: "doc.text", color: .blue, isSelected: false, isDropTargeted: true
                ),
                named: dark ? "dark" : "light",
                colorScheme: dark ? .dark : .light
            )
        }
    }

    /// Regression guard: the leading "All" chip in `CommandBarView`'s horizontal `ScrollView` must not have its left
    /// semicircular cap shaved flat or its stroke clipped at `x = 0`.
    func test_commandBarChipsRow_leadingAllChipIsNotClipped() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        for (order, name, symbol, hex) in [
            (0, "Snippets", "doc.text", "#2F7A49"),
            (1, "Work", "briefcase", "#2B6CB0")
        ] {
            context.insert(Pinboard(
                name: name, symbolName: symbol, colorHex: hex, sortOrder: order,
                isSmart: false, smartPredicateData: nil, triggerBundleID: nil
            ))
        }
        try context.save()
        let appState = AppState()
        appState.historyContainer = container
        appState.historyStore = HistoryStore(container: container)
        appState.isSearchActive = false

        let size = CGSize(width: 460, height: 46)
        for dark in [false, true] {
            let ground = Color(hex: AppTheme.basil.groundHex(dark: dark)) ?? .black
            let root = CommandBarView()
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(width: size.width, height: size.height, alignment: .leading)
                .background(ground)
                .environment(appState)
                .defaultAppStorage(AppDefaults.store)
                .modelContainer(container)
                .preferredColorScheme(dark ? .dark : .light)
                .inBrandAccent()
            let controller = NSHostingController(rootView: root)
            controller.view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            settledInWindow(controller, size: size) {
                withSnapshotTesting(record: .missing) {
                    assertSnapshot(
                        of: controller,
                        as: .image(size: size),
                        named: dark ? "dark" : "light"
                    )
                }
            }
        }
    }
}
