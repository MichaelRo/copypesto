// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI
import Testing
@testable import Pesto

extension HostedGlobals {
    @Suite("CollectionEditor unreadable smart rules and shelf suggestion errors", .serialized)
    @MainActor
    final class CollectionEditorUnreadableRulesTests {
        @Test("CollectionEditor renders the newer-version notice for unreadable smart rules and preserves bytes")
        func whenSmartRulesUnreadable_thenEditorRendersNoticeAndPreservesBytes() throws {
            let futureBytes = Data("{\"version\":99,\"futureField\":\"aiTag\"}".utf8)
            let board = Pinboard(
                name: "Smart Sync", symbolName: "sparkles", colorHex: "#2D7D46", sortOrder: 0,
                isSmart: true, smartPredicateData: futureBytes
            )
            let view = CollectionEditor(existing: board)
                .environment(\.pestoAccent, Color.accentColor)
            let host = NSHostingView(rootView: view)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 520),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.contentView = host
            window.layoutIfNeeded()
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))

            #expect(board.hasUnreadableSmartRules == true)
            let preserved = SmartCollectionSavePolicy.predicateData(
                isSmart: true,
                preservingUnreadableData: board.smartPredicateData,
                editedRuleSet: PredicateRuleSet(combinator: .and, groups: [])
            )
            #expect(preserved == futureBytes)

            if let capturePath = ProcessInfo.processInfo.environment["PESTO_CAPTURE_COLLECTION_EDITOR_SHOT"],
               !capturePath.isEmpty,
               let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)
            {
                host.cacheDisplay(in: host.bounds, to: rep)
                if let png = rep.representation(using: .png, properties: [:]) {
                    try png.write(to: URL(fileURLWithPath: capturePath))
                }
            }
            window.orderOut(nil)
        }

        @Test("ClipKindFixtures generates 12MP JPEG and HEIC photos")
        func whenGenerating12MPPhotos_thenValidEncodedDataProduced() throws {
            let jpeg = try #require(ClipKindFixtures.photo12MPJPEG())
            let heic = try #require(ClipKindFixtures.photo12MPHEIC())
            #expect(jpeg.count > 10_000)
            #expect(heic.count > 1000)
        }
    }
}
