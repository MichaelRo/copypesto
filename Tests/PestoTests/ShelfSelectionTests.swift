// SPDX-License-Identifier: MIT
import AppKit
import CryptoKit
import Foundation
import PestoCore
import SwiftData
import Testing
@testable import Pesto

private final class SpokenWords {
    var all: [String] = []
}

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

        private func press(_ characters: String, keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = []) throws {
            let panel = try #require(NSApp.windows.last { $0 is OverlayPanel && $0.isVisible })
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
            ))
            NSApp.sendEvent(event)
        }

        private func pressSelectAll() throws {
            try press("a", keyCode: 0, .command)
        }

        private func pressDelete() throws {
            try press("\u{7F}", keyCode: 51)
        }

        private func listening(_ body: (SpokenWords) async throws -> Void) async rethrows {
            let spoken = SpokenWords()
            let original = Announcer.speak
            Announcer.speak = { message, _ in spoken.all.append(message) }
            defer { Announcer.speak = original }
            try await body(spoken)
        }

        private func holds(_ condition: @escaping @MainActor () -> Bool) async -> Bool {
            await PollUntil.holds(timeout: .seconds(5), interval: .milliseconds(20), condition)
        }

        @Test(
            "a search or switching to Pinned that hides every selected clip keeps the selection until Escape clears it"
        )
        func whenSearchingOrSwitchingToPinned_thenTheSelectionStays() async throws {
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
            try await Task.sleep(for: .milliseconds(150))
            #expect(appState.isSelectionBarVisible)

            try press("\u{1B}", keyCode: 53)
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

        @Test("closing the shelf withdraws the delete question, so reopening never shows or carries out an old one")
        func whenTheShelfCloses_thenTheDeleteQuestionIsGone() async throws {
            let (controller, appState) = try await shelf()
            defer { controller.hide(immediately: true) }
            try await listening { spoken in
                let asked = { spoken.all.count { $0.contains("gamma") && $0.contains("Return deletes") } }
                #expect(await holds {
                    if asked() == 0 { try? pressDelete() }
                    return asked() == 1
                })

                appState.isOverlayVisible = false
                try await Task.sleep(for: .milliseconds(300))
                appState.isOverlayVisible = true

                #expect(await holds {
                    if asked() == 1 { try? pressDelete() }
                    return asked() == 2
                }, "asked again only if the first question had been withdrawn")
            }
        }

        @Test("Show acts on the focused result when the search hides every selected clip")
        func whenTheSelectionIsHidden_thenShowReachesTheFocusedClip() async throws {
            let (controller, appState) = try await shelf()
            defer { controller.hide(immediately: true) }
            appState.isContentHiddenManually = true
            #expect(await holds {
                try? pressSelectAll()
                return appState.isSelectionBarVisible
            })
            let gamma = try #require(appState.historyStore?.items.first { $0.displayPreviewText == "gamma" })
            try press(" ", keyCode: 49)
            appState.searchText = "gamma"
            try await Task.sleep(for: .milliseconds(500))

            try press("e", keyCode: 14, .command)

            #expect(await holds { appState.revealedCoverIDs == [gamma.id] })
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
