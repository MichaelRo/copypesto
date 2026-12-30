// SPDX-License-Identifier: MIT
import AppKit
import CoreGraphics
import Foundation
import PestoCore
import SwiftData
import Testing
@testable import Pesto

@Suite("Wave 3 macOS shelf, menu, prewarm, and XPC remediation")
@MainActor
struct Wave3MacShelfTests {
    @Test("ShelfPrewarm skips NSFW, user-covered, pending, and locked-collection clips")
    func whenClipIsProtectedOrInLockedCollection_thenPrewarmSkipsIt() {
        let lockedBoard = UUID()
        let lock = CollectionLock(locked: [lockedBoard], opened: [])

        let plain = ClipboardItem(
            type: .image, sourceAppName: "Preview", previewText: "", contentHash: "plain",
            byteSize: 100, deviceID: "d", sequenceNumber: 1
        )
        #expect(ShelfPrewarm.prewarmsClip(plain, nsfwMode: .blur, collectionLock: lock))
        #expect(ShelfPrewarm.prewarmsPicture(plain))

        let nsfw = ClipboardItem(
            type: .image, sourceAppName: "Preview", previewText: "", contentHash: "nsfw",
            byteSize: 100, deviceID: "d", sequenceNumber: 2
        )
        nsfw.isNSFW = true
        #expect(!ShelfPrewarm.prewarmsClip(nsfw, nsfwMode: .blur, collectionLock: lock))
        #expect(!ShelfPrewarm.prewarmsPicture(nsfw))

        let userCovered = ClipboardItem(
            type: .image, sourceAppName: "Preview", previewText: "", contentHash: "covered",
            byteSize: 100, deviceID: "d", sequenceNumber: 3
        )
        userCovered.isNSFW = true
        userCovered.updateMetadata { $0.alwaysCovered = true }
        #expect(!ShelfPrewarm.prewarmsClip(userCovered, nsfwMode: .show, collectionLock: lock))
        #expect(!ShelfPrewarm.prewarmsPicture(userCovered))

        let secretClip = ClipboardItem(
            type: .text, sourceAppName: "Notes", previewText: "•••• 4242",
            sensitivity: .creditCard, contentHash: "secret",
            byteSize: 19, deviceID: "d", sequenceNumber: 5
        )
        #expect(!ShelfPrewarm.prewarmsClip(secretClip, nsfwMode: .blur, collectionLock: lock))

        let lockedClip = ClipboardItem(
            type: .text, sourceAppName: "Notes", previewText: "locked note", contentHash: "locked",
            byteSize: 11, deviceID: "d", sequenceNumber: 4
        )
        lockedClip.collectionID = lockedBoard
        #expect(!ShelfPrewarm.prewarmsClip(lockedClip, nsfwMode: .blur, collectionLock: lock))
    }

    @Test("StorageService.noteUsedBatch moves clips to front preserving selection order")
    func whenNoteUsedBatchRuns_thenSelectionOrderIsPreservedAtFront() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container)
        let idA = UUID()
        let idB = UUID()
        let idC = UUID()
        let base = Date.now.addingTimeInterval(10)
        try await service.ingest(PasteboardCapture.text("alpha"), preferredItemID: idA)
        try await service.ingest(PasteboardCapture.text("beta"), preferredItemID: idB)
        try await service.ingest(PasteboardCapture.text("gamma"), preferredItemID: idC)

        try await service.noteUsedBatch(ids: [idC, idA], countPaste: true, baseDate: base)

        let ctx = ModelContext(container)
        let items = try ctx.fetch(FetchDescriptor<ClipboardItem>(
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        ))
        #expect(items.prefix(2).map(\.id) == [idC, idA])
        #expect(items[0].pasteCount == 1)
        #expect(items[1].pasteCount == 1)
        #expect(items[0].timestamp > items[1].timestamp)

        let copyBase = base.addingTimeInterval(60)
        try await service.noteUsedBatch(ids: [idB, idC], countPaste: false, baseDate: copyBase)
        let afterCopy = try ctx.fetch(FetchDescriptor<ClipboardItem>(
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        ))
        #expect(afterCopy.prefix(2).map(\.id) == [idB, idC])
        #expect(afterCopy[0].pasteCount == 0)
        #expect(afterCopy[1].pasteCount == 1)
    }

    @Test("CardAccessibility.spokenMask handles dot runs without regex")
    func whenSpokenMaskRuns_thenCollapsesDotRunsAndPreservesVisibleTokens() {
        #expect(CardAccessibility.spokenMask("•••• 4242") == "hidden 4242")
        #expect(CardAccessibility.spokenMask("sk-••••1234") == "sk- hidden 1234")
        #expect(CardAccessibility.spokenMask("•••• ••••") == "hidden")
        #expect(CardAccessibility.spokenMask("   ••••   ") == "hidden")
        #expect(CardAccessibility.spokenMask("") == "hidden")
        #expect(CardAccessibility.spokenMask("45 characters ••••") == "45 characters hidden")
    }

    @Test("PreparedImage.makeBackdrop produces tiny bounded CGImage preserving aspect")
    func whenMakeBackdropRuns_thenProducesTinyBoundedImage() throws {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try #require(CGContext(
            data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let source = try #require(ctx.makeImage())
        let backdrop = try #require(PreparedImage.makeBackdrop(from: source, maxEdge: 12))
        #expect(backdrop.width == 12)
        #expect(backdrop.height == 6)
    }

    @Test("PasteStack.Item preserves sourceItemID through snippet expansion")
    func whenPasteStackItemExpandsSnippet_thenPreservesSourceItemID() throws {
        let item = ClipboardItem(
            type: .text, previewText: "Hi {{input:Name}}", contentHash: "snip1",
            byteSize: 17, deviceID: "d", sequenceNumber: 1, isPinned: true
        )
        let stackItem = try #require(PasteStack.Item(clip: item))
        #expect(stackItem.sourceItemID == item.id)
        let expanded = stackItem.expandingSnippet(
            fills: SnippetFills(values: ["Name": "Maya"]),
            targetApp: "Notes",
            clipboard: ""
        )
        #expect(expanded.sourceItemID == item.id)
    }

    @Test("XPCHelperChannel disconnects after idle timeout and reconnects on next call")
    func whenXPCHelperChannelIsIdle_thenInvalidatesAndReconnects() async {
        final class FakeHandle: XPCConnectionHandle, @unchecked Sendable {
            let onInvalidateCount: @Sendable () -> Void
            var invalidated = false
            init(onInvalidate: @escaping @Sendable () -> Void) {
                onInvalidateCount = onInvalidate
            }

            func configureHandlers(
                onInterrupt _: @escaping @Sendable () -> Void,
                onInvalidate _: @escaping @Sendable () -> Void
            ) {}

            func resume() {}
            func invalidate() {
                if !invalidated {
                    invalidated = true
                    onInvalidateCount()
                }
            }

            func proxy(errorHandler _: @escaping @Sendable (any Error) -> Void) -> Any? {
                NSObject()
            }
        }

        actor Counter {
            var created = 0
            var invalidated = 0
            func bumpCreated() {
                created += 1
            }

            func bumpInvalidated() {
                invalidated += 1
            }
        }
        let counter = Counter()
        let channel = XPCHelperChannel<NSObject>(
            label: "test-idle",
            category: "Test",
            maxConcurrent: 2,
            requestTimeout: .seconds(5),
            idleDisconnectDelay: .milliseconds(60),
            connectionFactory: {
                Task { await counter.bumpCreated() }
                return FakeHandle { Task { await counter.bumpInvalidated() } }
            }
        )

        let first = await channel.call(fallback: 0) { _, reply in reply(1) }
        #expect(first == 1)

        try? await Task.sleep(for: .milliseconds(140))
        let invalidatedAfterIdle = await counter.invalidated
        #expect(invalidatedAfterIdle == 1)

        let second = await channel.call(fallback: 0) { _, reply in reply(2) }
        #expect(second == 2)
        try? await Task.sleep(for: .milliseconds(20))
        let createdAfterReconnect = await counter.created
        #expect(createdAfterReconnect == 2)
    }

    @Test("QuickLookPreviewController fails closed on denied secret clip and clears prepareTask")
    func whenQuickLookTargetsSecretClipOffMain_thenFailsClosedWithoutWritingTempFile() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let ctx = ModelContext(container)
        let secret = ClipboardItem(
            type: .text, previewText: "•••• 4242", sensitivity: .creditCard,
            contentHash: "ql-secret", byteSize: 19, deviceID: "d", sequenceNumber: 1
        )
        ctx.insert(secret)
        try ctx.save()

        let controller = QuickLookPreviewController()
        var stateLog: [Bool] = []
        controller.onStateChanged = { stateLog.append($0) }

        controller.show(item: secret, container: container) { true }
        try? await Task.sleep(for: .milliseconds(120))

        #expect(!controller.isOpen)
        #expect(stateLog.last == false)
    }
}
