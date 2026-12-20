// SPDX-License-Identifier: MIT
import AppKit
import Foundation
import PestoCore
import SwiftData
import Testing
@testable import Pesto

extension HostedGlobals {
    @Suite("Capture, paste, and launch hardening", .serialized)
    @MainActor
    final class CapturePasteAndLaunchTests {
        private func makeInMemoryStore() throws -> (ModelContainer, ClipboardItem) {
            let schema = Schema([ClipboardItem.self, ClipboardBlob.self, Pinboard.self])
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            let container = try ModelContainer(for: schema, configurations: [config])
            let context = ModelContext(container)
            let snippetText = "Dear {{input:Name}}, welcome!"
            let item = ClipboardItem(
                type: .text,
                previewText: snippetText,
                contentHash: "cor019-hash",
                byteSize: snippetText.utf8.count,
                deviceID: "test-device",
                sequenceNumber: 1,
                isPinned: true
            )
            item.pinnedHotkeyIndex = 1
            context.insert(item)
            try context.save()
            return (container, item)
        }

        // MARK: - COR-019

        @Test("COR-019: cancelling a fill-in snippet leaves the clipboard completely untouched")
        func whenFillInPromptCancelled_thenClipboardIsUnchanged() async throws {
            let (container, item) = try makeInMemoryStore()
            let delegate = AppDelegate()
            delegate.appState.historyContainer = container
            delegate.installSleepWakeObservers()
            defer { delegate.removeSleepWakeObservers() }

            AppPasteboard.general.clearContents()
            AppPasteboard.general.setString("original clipboard value", forType: .string)
            let beforeChangeCount = AppPasteboard.general.changeCount

            // Trigger paste via executePasteItem (which defers template write until fill-in resolves).
            delegate.executePasteItem(item)

            for _ in 0..<200 where !delegate.fillInPrompt.isShowing {
                try? await Task.sleep(for: .milliseconds(10))
            }
            #expect(delegate.fillInPrompt.isShowing)
            #expect(AppPasteboard.general.changeCount == beforeChangeCount)
            #expect(AppPasteboard.general.string(forType: .string) == "original clipboard value")

            // Cancel the prompt via sleep interruption (identical to Escape returning nil).
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
            for _ in 0..<200 where delegate.fillInPrompt.isShowing || delegate.pasteTasks.isRunning {
                try? await Task.sleep(for: .milliseconds(10))
            }
            #expect(!delegate.fillInPrompt.isShowing)
            #expect(AppPasteboard.general.changeCount == beforeChangeCount)
            #expect(AppPasteboard.general.string(forType: .string) == "original clipboard value")

            // Shelf paste path (`writeItem(..., deferTemplatePlaceholders: true)`) also leaves the board untouched.
            let deferred = delegate.appState.writeItem(item, deferTemplatePlaceholders: true)
            #expect(deferred != nil)
            #expect(AppPasteboard.general.changeCount == beforeChangeCount)
            #expect(AppPasteboard.general.string(forType: .string) == "original clipboard value")
        }

        // MARK: - PLT-018

        @Test("PLT-018: pesto:// URLs arriving before launch finishes are queued (max 8) and drained on finish")
        func whenPestoURLsArriveBeforeLaunchFinishes_thenQueuedAndDrained() throws {
            let delegate = AppDelegate()
            #expect(!delegate.launchFinished)
            #expect(delegate.pendingOpenURLs.isEmpty)

            let urls = try (1...10).map { index in
                try #require(URL(string: "pesto://search?q=item\(index)"))
            }
            delegate.application(NSApp, open: urls)
            #expect(delegate.pendingOpenURLs.count == 8)
            #expect(delegate.pendingOpenURLs.first?.absoluteString == "pesto://search?q=item3")
            #expect(delegate.pendingOpenURLs.last?.absoluteString == "pesto://search?q=item10")

            delegate.drainPendingOpenURLs()
            #expect(delegate.launchFinished)
            #expect(delegate.pendingOpenURLs.isEmpty)
            #expect(delegate.appState.searchText == "item10")
        }
    }
}
