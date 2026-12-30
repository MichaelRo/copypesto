// SPDX-License-Identifier: MIT
import AppKit
import SwiftUI

/// The one small filter/tag chip: a tinted capsule that is a real button with a comfortable target.
struct PestoChip: View {
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var systemDifferentiate
    @Environment(\.differentiateWithoutColorOverride) private var differentiateOverride
    let label: String
    var icon: String?
    /// A picture in place of a symbol, such as an app's own icon on a source-app chip.
    var iconImage: NSImage?
    var tint: Color?
    let isActive: Bool
    /// The keyboard is on this chip (Tab in search): it is drawn with a focus ring.
    var hasKeyboardCursor = false
    /// When true (shelf app chips), shows only the icon at rest and opens the label on keyboard focus or
    /// selection.
    var collapsesLabel = false
    /// Suppresses the system tooltip when a floating hover pill already displays the chip's name.
    var suppressesHelp = false
    var helpText: String?
    /// Notifies the parent when macOS keyboard focus enters or leaves this chip.
    var onFocusChange: ((Bool) -> Void)?
    /// A chip that opens a native menu (the More chip of When); `action` is then unused. `openRequest` opens it from
    /// the keyboard.
    var menuItems: [PopUpMenuItem]?
    var openRequest = 0
    let action: () -> Void

    @State private var isHovered = false
    @FocusState private var isKeyboardFocused: Bool

    private var color: Color {
        tint ?? accent
    }

    private var hasFocus: Bool {
        hasKeyboardCursor || isKeyboardFocused
    }

    private var isLabelVisible: Bool {
        !collapsesLabel || isActive || hasFocus
    }

    private var fillOpacity: Double {
        if isActive { return 0.25 }
        return isHovered ? 0.18 : 0.10
    }

    private var borderOpacity: Double {
        if isActive { return contrast == .increased ? 0.85 : 0.55 }
        let inactive = AdaptiveContrast.inactiveOutlineOpacity(
            contrast: contrast, differentiateWithoutColor: differentiateOverride ?? systemDifferentiate
        )
        if isHovered { return max(inactive, contrast == .increased ? 0.65 : 0.28) }
        return inactive
    }

    var body: some View {
        control
            .focused($isKeyboardFocused)
            .focusEffectDisabled()
            .onHover { over in
                withAnimation(Motion.animation(.pestoQuick)) { isHovered = over }
            }
            .onChange(of: isKeyboardFocused) { _, focused in onFocusChange?(focused) }
            .help(suppressesHelp ? "" : (helpText ?? label))
            .accessibilityLabel(label)
            .accessibilityHint(suppressesHelp ? (helpText ?? "") : "")
            .accessibilityValue(collapsesLabel && isActive ? "selected" : "")
            .accessibilityAddTraits(isActive ? .isSelected : [])
            .animation(Motion.animation(.pestoQuick), value: isLabelVisible)
            .animation(Motion.animation(.pestoQuick), value: isActive)
    }

    @ViewBuilder
    private var control: some View {
        if let menuItems {
            PopUpMenuButton(items: menuItems, openRequest: openRequest) { chipContent }
                .buttonStyle(.plain)
        } else {
            Button(action: action) { chipContent }
                .buttonStyle(.plain)
        }
    }

    private var chipContent: some View {
        HStack(spacing: 4) {
            // A shape as well as a color: a selected chip must not depend on seeing the tint.
            if isActive, !collapsesLabel {
                Image(systemName: "checkmark").font(.caption2.weight(.bold)).accessibilityHidden(true)
            }
            if let iconImage {
                Image(nsImage: iconImage)
                    .resizable()
                    .frame(width: 14, height: 14)
                    .accessibilityHidden(true)
            } else if let icon {
                Image(systemName: icon)
            }
            if isLabelVisible {
                Text(label)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    // A chip is as wide as its label up to 200 points (a collection named with a sentence no longer
                    // pushes the row into the toolbar): an active one, with its check mark, was cut to "Any ti…".
                    .frame(maxWidth: 200)
                    .fixedSize(horizontal: true, vertical: false)
                if isActive, collapsesLabel {
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.bold))
                        .accessibilityHidden(true)
                }
            }
            if menuItems != nil {
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).accessibilityHidden(true)
            }
        }
        .font(.caption.weight(.medium))
        .padding(.leading, collapsesLabel ? 5 : 9)
        .padding(.trailing, collapsesLabel && !isLabelVisible ? 5 : 9)
        .frame(minWidth: 24, minHeight: 24)
        .fixedSize(horizontal: true, vertical: false)
        .background(Capsule(style: .circular).fill(color.opacity(fillOpacity)))
        // At standard contrast the tint alone marks an inactive chip; under Increase Contrast it gets a border.
        // `.circular` avoids a macOS CoreAnimation `.continuous` capsule strokeBorder artifact (vertical bars at ends).
        .overlay(Capsule(style: .circular).strokeBorder(
            color.opacity(borderOpacity),
            lineWidth: 1
        ))
        // Primary text on a light tint of the accent always reads; accent-colored text could not for every accent.
        .foregroundStyle(isActive || isHovered || hasFocus || contrast == .increased ? Color.primary : Color.primary
            .opacity(0.75))
        .contentShape(Capsule(style: .circular))
        .overlay(Capsule(style: .circular).strokeBorder(accent, lineWidth: hasFocus ? 2 : 0).padding(-2))
    }
}
