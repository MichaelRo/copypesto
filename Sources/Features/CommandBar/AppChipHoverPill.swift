// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// Drives the zero-layout-shift floating name pill for collapsed macOS app chips.
///
/// Kept as a tiny `@Observable` model observed only by `AppChipHoverPillOverlay` so hovering across app chips
/// triggers zero `CommandBarView` or `GridView` body re-evaluations.
@Observable
@MainActor
final class AppChipHoverModel {
    private(set) var revealed: SourceApp?
    @ObservationIgnored private var intent = ChipHoverIntent<String>()
    @ObservationIgnored private var hoveredIDs: [String] = []
    @ObservationIgnored private var chipsByID: [String: SourceApp] = [:]
    @ObservationIgnored private var activeFilter: Set<String> = []
    @ObservationIgnored private var focusedBundleID: String?
    @ObservationIgnored private var pendingTask: Task<Void, Never>?
    @ObservationIgnored private let schedulesTasks: Bool

    init(schedulesTasks: Bool = true) {
        self.schedulesTasks = schedulesTasks
    }

    func hoverChanged(
        bundleID: String,
        isHovering: Bool,
        collapsesLabels: Bool,
        chips: [SourceApp],
        activeFilter: Set<String>,
        now: Double = ProcessInfo.processInfo.systemUptime
    ) {
        updateCatalog(chips)
        self.activeFilter = activeFilter
        guard collapsesLabels else {
            clear()
            return
        }
        if isHovering {
            hoveredIDs.removeAll { $0 == bundleID }
            hoveredIDs.append(bundleID)
        } else {
            hoveredIDs.removeAll { $0 == bundleID }
        }
        let target = hoveredIDs.last.flatMap { isInlineVisible($0) ? nil : $0 }
        intent.pointerMoved(over: target, at: now)
        syncRevealed()
        scheduleNextTick(now: now)
    }

    func setFocused(bundleID: String?) {
        focusedBundleID = bundleID
        if let bundleID, revealed?.bundleID == bundleID || intent.expanded == bundleID {
            clear()
        }
    }

    func syncChips(_ chips: [SourceApp], activeFilter: Set<String>) {
        updateCatalog(chips)
        self.activeFilter = activeFilter
        let validIDs = Set(chips.map(\.bundleID)).subtracting(activeFilter)
        hoveredIDs.removeAll { !validIDs.contains($0) }
        intent.prune(keeping: validIDs)
        syncRevealed()
        if !intent.isPending {
            pendingTask?.cancel()
            pendingTask = nil
        }
    }

    func updateActiveFilter(_ filter: Set<String>) {
        activeFilter = filter
        clear()
    }

    func clear() {
        pendingTask?.cancel()
        pendingTask = nil
        hoveredIDs.removeAll()
        intent.reset()
        if revealed != nil {
            withAnimation(Motion.animation(.pestoQuick)) { revealed = nil }
        }
    }

    /// Synchronously advances the intent clock — exposed for deterministic unit tests.
    func tickForTesting(at now: Double) {
        intent.tick(at: now)
        syncRevealed()
    }

    private func isInlineVisible(_ bundleID: String) -> Bool {
        activeFilter.contains(bundleID) || focusedBundleID == bundleID
    }

    private func updateCatalog(_ chips: [SourceApp]) {
        chipsByID = Dictionary(chips.map { ($0.bundleID, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func syncRevealed() {
        let next = intent.expanded.flatMap { id -> SourceApp? in
            guard !isInlineVisible(id) else { return nil }
            return chipsByID[id]
        }
        if next != revealed {
            withAnimation(Motion.animation(.pestoQuick)) { revealed = next }
        }
    }

    private func scheduleNextTick(now: Double) {
        pendingTask?.cancel()
        pendingTask = nil
        guard schedulesTasks, let deadline = intent.nextDeadline, let delay = intent.nextDelay(at: now) else { return }
        let sleepSeconds = max(delay, 0.001)
        pendingTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(sleepSeconds))
            guard !Task.isCancelled, let self else { return }
            let wakeNow = max(ProcessInfo.processInfo.systemUptime, deadline)
            intent.tick(at: wakeNow)
            syncRevealed()
            scheduleNextTick(now: wakeNow)
        }
    }
}

struct AppChipAnchorKey: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]

    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Anchors the hovered app chip's name pill 4 pt below the chip in `CommandBarView`'s coordinate space so it never
/// shifts neighboring chips or gets clipped by `searchScopeStrip`'s `ScrollView`.
struct AppChipHoverPillOverlay: View {
    @Environment(AppState.self) private var appState
    @Environment(\.layoutDirection) private var layoutDirection
    let model: AppChipHoverModel
    let anchors: [String: Anchor<CGRect>]
    var visibleBoundsAnchor: Anchor<CGRect>?
    var isContentCovered = false

    nonisolated static let verticalGap: CGFloat = 4
    nonisolated static let edgeMargin: CGFloat = 4

    nonisolated static func clampedCenterX(
        anchorMidX: CGFloat,
        pillWidth: CGFloat,
        containerWidth: CGFloat,
        margin: CGFloat = edgeMargin
    )
    -> CGFloat {
        let half = pillWidth / 2
        let minX = margin + half
        let maxX = containerWidth - margin - half
        guard minX <= maxX else { return containerWidth / 2 }
        return min(max(anchorMidX, minX), maxX)
    }

    var body: some View {
        let activeTarget: (app: SourceApp, anchor: Anchor<CGRect>)? = {
            guard let app = model.revealed,
                  !isContentCovered,
                  !appState.isHistoryLocked,
                  !appState.isDragging,
                  !appState.appChipFilter.contains(app.bundleID),
                  let anchor = anchors[app.bundleID] else { return nil }
            return (app, anchor)
        }()

        ZStack {
            if let target = activeTarget {
                GeometryReader { proxy in
                    let rect = proxy[target.anchor]
                    let visibleRect = visibleBoundsAnchor.map { proxy[$0] }
                        ?? CGRect(origin: .zero, size: proxy.size)
                    if visibleRect.contains(CGPoint(x: rect.midX, y: rect.midY)) {
                        // Single-pass placement in physical LTR coordinates so width clamping and RTL positioning
                        // are exact on frame 0 with zero jump and Dynamic Type height grows cleanly.
                        PillPlacementLayout(anchorRect: rect, verticalGap: Self.verticalGap, margin: Self.edgeMargin) {
                            AppChipHoverPill(
                                name: target.app.name,
                                iconImage: SourceIconCache.shared.image(forBundleID: target.app.bundleID)
                            )
                            .environment(\.layoutDirection, layoutDirection)
                        }
                        .environment(\.layoutDirection, .leftToRight)
                    }
                }
                .transition(
                    Motion.reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .scale(scale: 0.96, anchor: .top))
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct PillPlacementLayout: Layout {
        let anchorRect: CGRect
        let verticalGap: CGFloat
        let margin: CGFloat

        func sizeThatFits(proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize {
            CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
        }

        func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
            guard let subview = subviews.first else { return }
            let pillSize = subview.sizeThatFits(.unspecified)
            let centerX = AppChipHoverPillOverlay.clampedCenterX(
                anchorMidX: anchorRect.midX,
                pillWidth: pillSize.width,
                containerWidth: bounds.width,
                margin: margin
            )
            let topY = bounds.minY + anchorRect.maxY + verticalGap
            subview.place(
                at: CGPoint(x: bounds.minX + centerX, y: topY),
                anchor: .top,
                proposal: ProposedViewSize(pillSize)
            )
        }
    }
}

struct AppChipHoverPill: View {
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorSchemeContrast) private var contrast
    let name: String
    var iconImage: NSImage?

    static let minHeight: CGFloat = 24

    var body: some View {
        HStack(spacing: 5) {
            if let iconImage {
                Image(nsImage: iconImage)
                    .resizable()
                    .frame(width: 12, height: 12)
            }
            Text(name)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 200)
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .frame(minHeight: Self.minHeight)
        .fixedSize(horizontal: true, vertical: false)
        .background {
            ZStack {
                Capsule(style: .circular).fill(Color.opaqueSurface)
                Capsule(style: .circular).fill(accent.opacity(0.08))
            }
        }
        .overlay(
            Capsule(style: .circular)
                .strokeBorder(Color.primary.opacity(contrast == .increased ? 0.45 : 0.14), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 6, y: 2)
    }
}
