// SPDX-License-Identifier: MIT
import AppKit
import Observation
import PestoCore
import SwiftUI

/// Isolated observable model for the collection-chip reorder insertion bar so pointer movement during a drag never
/// invalidates `CommandBarView.body`.
@MainActor
@Observable
final class ChipInsertionModel {
    private(set) var bar: CollectionReorder.InsertionBar?
    @ObservationIgnored private var lastHapticBar: CollectionReorder.InsertionBar?

    func update(_ next: CollectionReorder.InsertionBar?) {
        guard bar != next else { return }
        bar = next
        if let next, next != lastHapticBar {
            lastHapticBar = next
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    func clearIfTargeting(_ id: UUID) {
        if bar?.target == id { bar = nil }
    }

    func clear() {
        bar = nil
        lastHapticBar = nil
    }
}

/// Non-observed geometry and drag-session scratchpad for `ChipRowDropDelegate` so preference updates and pointer
/// tracking never trigger SwiftUI body re-evaluations.
@MainActor
final class ChipGeometryBox {
    var frames: [UUID: CGRect] = [:]
    var frozenFrames: [UUID: CGRect]?
    var liveOrder: [UUID]?

    func resetDrag() {
        frozenFrames = nil
        liveOrder = nil
    }
}

/// Renders the unified accent `Capsule` insertion bar for a single collection chip.
/// SwiftUI automatically mirrors both `HStack` and `.offset(x:)` in RTL layouts.
struct ChipInsertionBarOverlay: View {
    let pinboardID: UUID
    let model: ChipInsertionModel
    @Environment(\.pestoAccent) private var accent

    private var insertionSide: CollectionReorder.Side? {
        guard let bar = model.bar, bar.target == pinboardID else { return nil }
        return bar.side
    }

    var body: some View {
        let side = insertionSide
        ZStack {
            if let side {
                HStack(spacing: 0) {
                    if side == .after { Spacer(minLength: 0) }
                    Capsule()
                        .fill(accent)
                        .frame(
                            width: DragVisualTokens.insertionBarWidth,
                            height: DragVisualTokens.chipInsertionHeight
                        )
                        .offset(x: side == .before ? -5 : 5)
                    if side == .before { Spacer(minLength: 0) }
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.animation(.pestoQuick), value: side)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Drop delegate for chip targets (`All`, `Pinned`, `+`) that accept only Pesto's own clip drags and cleanly reject
/// collection-chip drags and external drags from other apps.
struct ClipOnlyDropDelegate: DropDelegate {
    let appState: AppState
    @Binding var isTargeted: Bool
    let onDrop: () -> Bool

    func validateDrop(info _: DropInfo) -> Bool {
        appState.isDragging && appState.draggingItemID != nil && appState.draggingPinboardID == nil
    }

    func dropEntered(info: DropInfo) {
        guard validateDrop(info: info) else { return }
        if !isTargeted {
            isTargeted = true
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    func dropUpdated(info _: DropInfo) -> DropProposal? {
        guard appState.isDragging, appState.draggingItemID != nil, appState.draggingPinboardID == nil else {
            if isTargeted { isTargeted = false }
            return DropProposal(operation: .forbidden)
        }
        if !isTargeted { isTargeted = true }
        return DropProposal(operation: .copy)
    }

    func dropExited(info _: DropInfo) {
        isTargeted = false
    }

    func performDrop(info _: DropInfo) -> Bool {
        isTargeted = false
        guard appState.draggingItemID != nil, appState.draggingPinboardID == nil else { return false }
        return onDrop()
    }
}
