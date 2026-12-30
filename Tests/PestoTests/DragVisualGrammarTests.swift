// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import PestoCore
import Testing
@testable import Pesto

@Suite("Drag-and-drop visual grammar, RTL reorder, and isolated insertion models")
@MainActor
struct DragVisualGrammarTests {
    @Test("macOS DragVisualTokens expose the standardized pointer-density grammar")
    func whenMacTokensRead_thenMatchStandardizedGrammar() {
        #expect(DragVisualTokens.sourceDimmedOpacity == 0.35)
        #expect(DragVisualTokens.targetScale == 1.04)
        #expect(DragVisualTokens.targetFillOpacity == 0.28)
        #expect(DragVisualTokens.targetBorderWidth == 2)
        #expect(DragVisualTokens.cardInsertionVerticalInset == 8)
        #expect(DragVisualTokens.insertionBarWidth == 2.5)
        #expect(DragVisualTokens.chipInsertionHeight == 20)
        #expect(DragVisualTokens.insertionGlowRadius == 0)
    }

    @Test("ChipRowDropDelegate.fallbackOrder mirrors pointer and slot coordinates in RTL")
    func whenReorderingChipsInRTL_thenLeadingAndTrailingEdgesMirror() {
        let first = UUID()
        let second = UUID()
        let third = UUID()
        let baseOrder = [first, second, third]
        // In RTL, logical index 0 sits at the rightmost X coordinate and index 2 sits at the leftmost X coordinate.
        let rtlSlots: [UUID: CGRect] = [
            first: CGRect(x: 260, y: 0, width: 80, height: 24),
            second: CGRect(x: 160, y: 0, width: 80, height: 24),
            third: CGRect(x: 60, y: 0, width: 80, height: 24)
        ]

        let movedToLeading = ChipRowDropDelegate.fallbackOrder(
            source: third,
            baseOrder: baseOrder,
            insertionBar: nil,
            slots: rtlSlots,
            pointerX: 350,
            isRTL: true
        )
        #expect(movedToLeading == [third, first, second])

        let movedToTrailing = ChipRowDropDelegate.fallbackOrder(
            source: first,
            baseOrder: baseOrder,
            insertionBar: nil,
            slots: rtlSlots,
            pointerX: 20,
            isRTL: true
        )
        #expect(movedToTrailing == [second, third, first])
    }

    @Test("ChipInsertionModel and CardInsertionModel clear only matching targets")
    func whenInsertionModelClearedForTarget_thenUnrelatedTargetSurvives() {
        let targetA = UUID()
        let targetB = UUID()

        let chipModel = ChipInsertionModel()
        let barA = CollectionReorder.InsertionBar(target: targetA, side: .before)
        chipModel.update(barA)
        #expect(chipModel.bar == barA)
        chipModel.clearIfTargeting(targetB)
        #expect(chipModel.bar == barA)
        chipModel.clearIfTargeting(targetA)
        #expect(chipModel.bar == nil)

        let cardModel = CardInsertionModel()
        let barB = CollectionReorder.InsertionBar(target: targetB, side: .after)
        cardModel.update(barB)
        #expect(cardModel.bar == barB)
        cardModel.clearIfTargeting(targetA)
        #expect(cardModel.bar == barB)
        cardModel.clear()
        #expect(cardModel.bar == nil)
    }

    @Test("ChipGeometryBox resets drag session state without dropping measured frames")
    func whenChipGeometryReset_thenFramesStayAvailable() {
        let id = UUID()
        let frame = CGRect(x: 10, y: 0, width: 72, height: 24)
        let box = ChipGeometryBox()
        box.frames = [id: frame]
        box.frozenFrames = [id: frame]
        box.liveOrder = [id]

        box.resetDrag()
        #expect(box.frames[id] == frame)
        #expect(box.frozenFrames == nil)
        #expect(box.liveOrder == nil)
    }

    @Test("compactDragPreview conceals pending, privacy-blurred, secret, NSFW, and locked clips safely")
    func whenCardIsConcealedOrPending_thenDragPreviewNeverLeaksContentOrSecretStatus() {
        let pendingItem = ClipboardItem(
            type: .text,
            previewText: "unscreened sensitive draft",
            contentHash: "preview-pending",
            byteSize: 26,
            deviceID: "test",
            sequenceNumber: 1
        )
        pendingItem.analysisPending = true
        let pendingCard = ClipboardCard(item: pendingItem)
        #expect(pendingCard.isDragPreviewConcealed)
        #expect(pendingCard.dragPreviewTitle == String(localized: "Hidden clip"))

        let secretItem = ClipboardItem(
            type: .text,
            previewText: "ghp_****",
            sensitivity: .apiKey,
            contentHash: "preview-secret",
            byteSize: 40,
            deviceID: "test",
            sequenceNumber: 2
        )
        let secretCard = ClipboardCard(item: secretItem)
        #expect(secretCard.isDragPreviewConcealed)
        #expect(secretCard.dragPreviewTitle == String(localized: "Secret"))

        // Under screen-sharing / Hide Clip Contents, never distinguish "Secret" from "Hidden clip" (CoverFacts).
        let coveredSecretCard = ClipboardCard(item: secretItem, isPrivacyBlurred: true)
        #expect(coveredSecretCard.isDragPreviewConcealed)
        #expect(coveredSecretCard.dragPreviewTitle == String(localized: "Hidden clip"))

        let lockedCard = ClipboardCard(item: secretItem, previewsAllowed: false)
        #expect(lockedCard.isDragPreviewConcealed)
        #expect(lockedCard.dragPreviewTitle == String(localized: "Hidden clip"))

        let normalItem = ClipboardItem(
            type: .text,
            previewText: "Basil pesto recipe",
            contentHash: "preview-open",
            byteSize: 18,
            deviceID: "test",
            sequenceNumber: 3
        )
        let normalCard = ClipboardCard(item: normalItem)
        #expect(!normalCard.isDragPreviewConcealed)
        #expect(normalCard.dragPreviewTitle == "Basil pesto recipe")
    }
}
