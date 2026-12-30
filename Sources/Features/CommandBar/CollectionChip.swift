// SPDX-License-Identifier: MIT
import SwiftUI

/// A collection selector chip in the shelf's command bar. Uses the same 24 pt tinted circular capsule geometry as
/// `PestoChip` and always shows its icon and collection name (while app chips show only their icon at rest, reveal
/// their name in a floating pill on hover, and expand inline when active or focused).
struct CollectionChip: View {
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var systemDifferentiate
    @Environment(\.differentiateWithoutColorOverride) private var differentiateOverride
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    let name: String
    let symbolName: String
    let color: Color
    var isSelected: Bool = false
    /// Locked on this Mac (ADR 0003): a small lock follows the name.
    var isLocked = false
    /// Highlighted as an active clip drop target while dragging a clip over the chip.
    var isDropTargeted = false
    /// What VoiceOver says when it should differ from the visible name ("All" is "All collections").
    var spokenName: String?
    var onSelect: (() -> Void)?

    @State private var isHovered = false
    @FocusState private var isKeyboardFocused: Bool

    private var tintColor: Color {
        color == .primary ? accent : color
    }

    /// The collection's color on the glyph only, darkened on a light shelf so it reads at 3:1; the name is primary
    /// text.
    private var glyphColor: Color {
        tintColor.mix(with: scheme == .dark ? .white : .black, by: scheme == .dark ? 0.15 : 0.4)
    }

    private var fillOpacity: Double {
        if isDropTargeted { return DragVisualTokens.targetFillOpacity }
        if isSelected { return 0.25 }
        return isHovered ? 0.18 : 0.10
    }

    private var differentiate: Bool {
        differentiateOverride ?? systemDifferentiate
    }

    private var borderOpacity: Double {
        if isDropTargeted { return 1.0 }
        if isSelected { return contrast == .increased || differentiate ? 0.85 : 0.55 }
        let inactive = AdaptiveContrast.inactiveOutlineOpacity(
            contrast: contrast, differentiateWithoutColor: differentiate
        )
        if isHovered { return max(inactive, contrast == .increased ? 0.65 : 0.28) }
        return inactive
    }

    var body: some View {
        Button { onSelect?() } label: { chipLabel }
            .buttonStyle(.plain)
            .focused($isKeyboardFocused)
            .focusEffectDisabled()
            .onHover { over in
                withAnimation(Motion.animation(.pestoQuick)) { isHovered = over }
            }
            .help(name)
            .accessibilityLabel(spokenName ?? name)
            .accessibilityValue(isLocked ? String(localized: "Locked") : "")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityIdentifier(AccessibilityID.collectionChip(name))
            .scaleEffect(isDropTargeted && !(Motion.reduceMotionOverride ?? systemReduceMotion) ? DragVisualTokens
                .targetScale : 1)
            .animation(Motion.animation(.pestoQuick), value: isSelected)
            .animation(Motion.animation(.pestoQuick), value: isDropTargeted)
    }

    private var chipLabel: some View {
        HStack(spacing: 4) {
            CollectionIcon(symbolName: symbolName)
                .foregroundStyle(glyphColor)

            Text(name)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 200)
                .fixedSize(horizontal: true, vertical: false)
            if isLocked {
                Image(systemName: "lock.fill")
                    .imageScale(.small)
                    .pestoQuiet()
                    .accessibilityHidden(true)
            }
        }
        .font(.caption.weight(isSelected && differentiate ? .semibold : .medium))
        .padding(.horizontal, 9)
        .frame(minWidth: 24, minHeight: 24)
        .fixedSize(horizontal: true, vertical: false)
        .background(Capsule(style: .circular).fill(tintColor.opacity(fillOpacity)))
        // `.circular` avoids a macOS CoreAnimation `.continuous` capsule strokeBorder artifact (vertical bars at ends).
        .overlay(Capsule(style: .circular).strokeBorder(
            tintColor.opacity(borderOpacity),
            lineWidth: isDropTargeted ? DragVisualTokens.targetBorderWidth : (isSelected && differentiate ? 1.5 : 1)
        ))
        .foregroundStyle(
            isSelected || isHovered || isDropTargeted || isKeyboardFocused || contrast == .increased
                ? Color.primary
                : Color.primary.opacity(0.75)
        )
        .contentShape(Capsule(style: .circular))
        .overlay(Capsule(style: .circular).strokeBorder(accent, lineWidth: isKeyboardFocused ? 2 : 0).padding(-2))
    }
}
