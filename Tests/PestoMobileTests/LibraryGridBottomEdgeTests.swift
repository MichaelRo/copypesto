// SPDX-License-Identifier: MIT
import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import PestoCore
@testable import PestoMobile

@Suite("The iPhone and iPad grid runs under the bottom bar", .serialized)
@MainActor
struct LibraryGridBottomEdgeTests {
    private static let barHeight: CGFloat = 80

    private func grids(in view: UIView) -> [LibraryClipCollectionView] {
        ((view as? LibraryClipCollectionView).map { [$0] } ?? []) + view.subviews.flatMap(grids(in:))
    }

    private func settle(_ window: UIWindow) async throws {
        for _ in 0..<40 {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test("cards scroll behind the bar to the end of the screen, and the last one still clears it")
    func whenABarCoversTheBottom_thenCardsRunUnderItAndTheLastClearsIt() async throws {
        let scene = try await HostedScene.scene()
        let clips = try await MobileTestLibrary()
        for number in 0..<30 {
            try await clips.service.ingest(#require(ClipCapture.text("Clip number \(number)")))
        }
        _ = try await clips.settle()
        let library = LibraryModel()
        let host = UIHostingController(
            rootView: LibraryGrid(store: clips.store, showsChipRow: false)
                .environment(clips.state)
                .environment(library)
                .modelContainer(clips.service.modelContainer)
        )
        host.additionalSafeAreaInsets.bottom = Self.barHeight
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        try await settle(window)

        let grid = try #require(grids(in: window).first)
        #expect(grid.convert(grid.bounds, to: window).maxY == window.bounds.maxY)
        #expect(grid.adjustedContentInset.bottom >= Self.barHeight)
        let plainInset = grid.adjustedContentInset.bottom
        try await expectLastCardClears(window.bounds.maxY - plainInset, in: grid, window: window)

        library.isSelecting = true
        try await settle(window)
        #expect(grid.adjustedContentInset.bottom > plainInset)
        try await expectLastCardClears(
            window.bounds.maxY - grid.adjustedContentInset.bottom, in: grid, window: window
        )
    }

    private func expectLastCardClears(
        _ edge: CGFloat, in grid: LibraryClipCollectionView, window: UIWindow
    ) async throws {
        let last = IndexPath(item: grid.numberOfItems(inSection: 0) - 1, section: 0)
        grid.scrollToItem(at: last, at: .bottom, animated: false)
        try await settle(window)
        let cell = try #require(grid.cellForItem(at: last))
        #expect(cell.convert(cell.bounds, to: window).maxY <= edge + 0.5)
    }
}
