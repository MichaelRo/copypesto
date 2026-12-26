// SPDX-License-Identifier: MIT
import AppKit
import CryptoKit
import Foundation
import PestoCore
import SwiftData
import Testing
@testable import Pesto

extension HostedGlobals {
    @Suite("The selection on a real shelf", .serialized)
    @MainActor
    struct ShelfSelectionTests {
        private func shelf() async throws -> (OverlayWindowController, AppState) {
            let container = try ModelContainerSetup.makeInMemory()
            let service = StorageService(modelContainer: container)
            for (offset, text) in ["alpha", "beta", "gamma"].enumerated() {
                let data = Data(text.utf8)
                try await service.ingest(PasteboardCapture(
                    typeIdentifier: "public.utf8-plain-text", payload: data, payloadString: text,
                    timestamp: Date(timeIntervalSince1970: Double(1000 + offset)),
                    contentHash: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                ))
            }
            let store = HistoryStore(container: container)
            store.prefetch()
            let appState = AppState()
            appState.historyContainer = container
            appState.historyStore = store
            let controller = OverlayWindowController(appState: appState)
            controller.show()
            appState.isOverlayVisible = true
            return (controller, appState)
        }

        private func pressSelectAll() throws {
            let panel = try #require(NSApp.windows.last { $0 is OverlayPanel && $0.isVisible })
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, characters: "a",
                charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0
            ))
            NSApp.sendEvent(event)
        }

        private func holds(_ condition: @escaping @MainActor () -> Bool) async -> Bool {
            await PollUntil.holds(timeout: .seconds(5), interval: .milliseconds(20), condition)
        }

        @Test("a search that hides every selected clip keeps the selection, and leaving the collection drops it")
        func whenSearching_thenTheSelectionStays() async throws {
            let (controller, appState) = try await shelf()
            defer { controller.hide(immediately: true) }
            #expect(await holds {
                try? pressSelectAll()
                return appState.isSelectionBarVisible
            })

            appState.searchText = "nothing like this"
            #expect(await holds { appState.noResultsAdvice != nil }, "the search has run")
            #expect(appState.isSelectionBarVisible)

            appState.showPinnedOnly = true
            #expect(await holds { !appState.isSelectionBarVisible })
        }

        @Test("locking the history drops the selection")
        func whenTheHistoryLocks_thenNothingIsSelected() async throws {
            let (controller, appState) = try await shelf()
            defer { controller.hide(immediately: true) }
            #expect(await holds {
                try? pressSelectAll()
                return appState.isSelectionBarVisible
            })

            appState.isHistoryLocked = true

            #expect(await holds { !appState.isSelectionBarVisible })
        }

        @Test("what a menu built earlier reads is the shelf as it is now")
        func whenTheShelfChanges_thenAnOlderCopyOfTheGridSeesIt() {
            let grid = GridView()
            let menuCopy = grid
            let id = UUID()

            grid.contents.filteredIDs = [id]
            grid.contents.selection.selectAll([id])

            #expect(menuCopy.cachedFilteredIDs == [id])
            #expect(menuCopy.selection.contains(id))
        }
    }
}
