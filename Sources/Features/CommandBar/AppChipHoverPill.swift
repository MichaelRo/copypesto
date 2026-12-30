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
    @ObservationIgnored private var pendingTask: Task<Void, Never>?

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
        let target = hoveredIDs.last.flatMap { activeFilter.contains($0) ? nil : $0 }
        intent.pointerMoved(over: target, at: now)
        syncRevealed()
        scheduleNextTick(now: now)
    }

    func syncChips(_ chips: [SourceApp], activeFilter: Set<String>) {
        updateCatalog(chips)
        self.activeFilter = activeFilter
        let validIDs = Set(chips.map(\.bundleID))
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
        if let current = revealed, filter.contains(current.bundleID) {
            clear()
        } else if let expanded = intent.expanded, filter.contains(expanded) {
            clear()
        }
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

    private func updateCatalog(_ chips: [SourceApp]) {
        chipsByID = Dictionary(uniqueKeysWithValues: chips.map { ($0.bundleID, $0) })
    }

    private func syncRevealed() {
        let next = intent.expanded.flatMap { id -> SourceApp? in
            guard !activeFilter.contains(id) else { return nil }
            return chipsByID[id]
        }
        if next != revealed {
            withAnimation(Motion.animation(.pestoQuick)) { revealed = next }
        }
    }

    private func scheduleNextTick(now: Double) {
        pendingTask?.cancel()
        pendingTask = nil
        guard let delay = intent.nextDelay(at: now) else { return }
        pendingTask = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
            }
            guard !Task.isCancelled, let self else { return }
            let wakeNow = ProcessInfo.processInfo.systemUptime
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
    let model: AppChipHoverModel
    let anchors: [String: Anchor<CGRect>]
    var visibleBoundsAnchor: Anchor<CGRect>?
    @State private var pillWidth: CGFloat = 0

    static let verticalGap: CGFloat = 4
    static let edgeMargin: CGFloat = 4

    static func clampedCenterX(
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
        if let app = model.revealed,
           !appState.isHistoryLocked,
           !appState.isDragging,
           !appState.appChipFilter.contains(app.bundleID),
           let anchor = anchors[app.bundleID]
        {
            GeometryReader { proxy in
                let rect = proxy[anchor]
                let visibleRect = visibleBoundsAnchor.map { proxy[$0] }
                    ?? CGRect(origin: .zero, size: proxy.size)
                if rect.maxX > visibleRect.minX + 2, rect.minX < visibleRect.maxX - 2 {
                    let estimatedWidth = CGFloat(min(app.name.count, 24)) * 7 + 34
                    let effectiveWidth = pillWidth > 0 ? pillWidth : estimatedWidth
                    let centerX = Self.clampedCenterX(
                        anchorMidX: rect.midX,
                        pillWidth: effectiveWidth,
                        containerWidth: proxy.size.width
                    )
                    AppChipHoverPill(
                        name: app.name,
                        iconImage: SourceIconCache.shared.image(forBundleID: app.bundleID)
                    )
                    .onGeometryChange(for: CGFloat.self, of: \.size.width) { pillWidth = $0 }
                    .position(x: centerX, y: rect.maxY + Self.verticalGap + AppChipHoverPill.height / 2)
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
    }
}

struct AppChipHoverPill: View {
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorSchemeContrast) private var contrast
    let name: String
    var iconImage: NSImage?

    static let height: CGFloat = 24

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
        .frame(height: Self.height)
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
