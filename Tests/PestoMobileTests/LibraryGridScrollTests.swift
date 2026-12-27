// SPDX-License-Identifier: MIT
import SwiftUI
import Testing
import UIKit
@testable import PestoCore
@testable import PestoMobile

@Suite("The library grid scrolls up and down only")
@MainActor
struct LibraryGridScrollTests {
    private func scrollViews(in view: UIView) -> [UIScrollView] {
        ((view as? UIScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrollViews(in:))
    }

    private func settle(_ window: UIWindow) async throws {
        for _ in 0..<25 {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test("a card in any column brought to the top leaves the columns where they are", arguments: [1, 8, 13, 22, 39])
    func whenTheGridScrollsToACard_thenItNeverMovesSideways(index: Int) async throws {
        let scene = try await HostedScene.scene()
        let clips = try await MobileTestLibrary()
        for number in 0..<60 {
            try await clips.service.ingest(#require(ClipCapture.text("Clip number \(number)")))
        }
        try await clips.refreshed()
        let library = LibraryModel()
        library.scrollAnchor = CardIdentity(id: clips.store.items[index].id)
        let grid = LibraryGrid(store: clips.store, showsChipRow: false)
            .environment(clips.state).environment(library).modelContainer(clips.service.modelContainer)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 960, height: 700)
        window.rootViewController = UIHostingController(rootView: grid)
        window.isHidden = false
        defer { window.isHidden = true }

        try await settle(window)

        let scroll = try #require(scrollViews(in: window).max { $0.contentSize.height < $1.contentSize.height })
        #expect(scroll.contentSize.height > scroll.bounds.height)
        #expect(abs(scroll.contentOffset.x + scroll.adjustedContentInset.left) < 1, "\(scroll.contentOffset)")
        #expect(index < 8 || scroll.contentOffset.y > 0, "the grid went to the card")
    }
}
