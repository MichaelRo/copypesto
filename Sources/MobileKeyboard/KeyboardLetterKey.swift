// SPDX-License-Identifier: MIT
import PestoMobileUI
import SwiftUI
import UIKit

/// One letter on the search page (ADR 0022), drawn and pressed like iOS's: a callout over the key while it is held
/// (with brief release linger and edge clamping so fast taps register visually without clipping), slide-off cancel,
/// and after a moment the accents, chosen by sliding along them and typed on release. It types through `type`, which
/// the letters view routes to Pesto's own query only.
struct KeyboardLetterKey: View {
    let label: String
    let variants: [String]
    let size: CGSize
    let showsCallout: Bool
    var edgeBias: HorizontalAlignment = .center
    let type: (String) -> Void

    @State private var isPressed = false
    @State private var showsCalloutPreview = false
    @State private var showsVariants = false
    @State private var chosen = 0
    @State private var holdTask: Task<Void, Never>?
    @State private var lingerTask: Task<Void, Never>?
    @GestureState private var dragActive = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.pestoAccent) private var accent
    @Environment(\.pestoAccentLabel) private var accentLabel

    private var radius: CGFloat {
        sizeClass == .regular ? 7 : 5
    }

    private var keyFont: Font {
        size.height >= 40 ? .title2 : .title3
    }

    private var overlayAlignment: Alignment {
        switch edgeBias {
        case .leading: .bottomLeading
        case .trailing: .bottomTrailing
        default: .bottom
        }
    }

    var body: some View {
        Text(verbatim: label)
            .font(keyFont)
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .foregroundStyle(Color.primary)
            .frame(width: size.width, height: size.height)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(KeyboardKeyStyle.fill(
                        isAccent: false, isFunction: false, pressed: isPressed && !showsCallout,
                        dark: colorScheme == .dark, accent: accent
                    ))
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.6 : 0.35), radius: 0, x: 0, y: 1)
            }
            .overlay(alignment: overlayAlignment) { pressedOverlay }
            .contentShape(.rect(cornerRadius: radius))
            .gesture(press)
            .onChange(of: dragActive) { _, active in
                if !active, isPressed {
                    resetPress()
                }
            }
            .onChange(of: label) { _, _ in resetPress() }
            .onDisappear { resetPress() }
            .accessibilityElement()
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityAddTraits(.isKeyboardKey)
            .accessibilityAction { type(label) }
            .accessibilityActions {
                ForEach(variants, id: \.self) { variant in
                    Button { type(variant) } label: { Text(verbatim: variant) }
                }
            }
            .zIndex((isPressed || showsCalloutPreview) ? 1 : 0)
    }

    @ViewBuilder
    private var pressedOverlay: some View {
        if showsVariants {
            HStack(spacing: 0) {
                ForEach(Array(variants.enumerated()), id: \.offset) { index, variant in
                    Text(verbatim: variant)
                        .font(keyFont)
                        .foregroundStyle(index == chosen ? accentLabel : Color.primary)
                        .frame(width: size.width, height: size.height)
                        .background(
                            index == chosen ? accent : .clear,
                            in: RoundedRectangle(cornerRadius: radius, style: .continuous)
                        )
                }
            }
            .padding(4)
            .background(calloutFill, in: RoundedRectangle(cornerRadius: radius + 3, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 3, x: 0, y: 1)
            .fixedSize()
            .frame(width: size.width, alignment: edgeBias == .trailing ? .trailing : .leading)
            .offset(y: -size.height - 6)
            .accessibilityHidden(true)
        } else if showsCalloutPreview, showsCallout {
            Text(verbatim: label)
                .font(.largeTitle)
                .foregroundStyle(Color.primary)
                .frame(width: size.width * 1.45, height: size.height * 1.25)
                .background(calloutFill, in: RoundedRectangle(cornerRadius: radius + 3, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 3, x: 0, y: 1)
                .fixedSize()
                .offset(y: -size.height - 4)
                .accessibilityHidden(true)
        }
    }

    private var calloutFill: Color {
        colorScheme == .dark ? Color(white: 0.42) : .white
    }

    private func isInsideHitRegion(_ location: CGPoint) -> Bool {
        let horizontalSlack = max(size.width * 0.65, 16)
        let verticalSlack = max(size.height * 0.65, 18)
        return location.x >= -horizontalSlack
            && location.x <= size.width + horizontalSlack
            && location.y >= -verticalSlack
            && location.y <= size.height + verticalSlack
    }

    private func resetPress() {
        holdTask?.cancel()
        holdTask = nil
        lingerTask?.cancel()
        lingerTask = nil
        isPressed = false
        showsVariants = false
        showsCalloutPreview = false
    }

    private var press: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($dragActive) { _, state, _ in
                state = true
            }
            .onChanged { value in
                if !isPressed {
                    lingerTask?.cancel()
                    lingerTask = nil
                    isPressed = true
                    showsCalloutPreview = showsCallout
                    UIDevice.current.playInputClick()
                    guard !variants.isEmpty else { return }
                    holdTask = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(420))
                        guard !Task.isCancelled, isPressed, !variants.isEmpty else { return }
                        chosen = edgeBias == .trailing ? variants.count - 1 : 0
                        showsVariants = true
                    }
                }
                if showsVariants, !variants.isEmpty {
                    let delta = edgeBias == .trailing ? -value.translation.width : value.translation.width
                    let step = Int(((delta + size.width / 2) / size.width).rounded(.down))
                    let rawIndex = min(max(step, 0), variants.count - 1)
                    chosen = edgeBias == .trailing ? (variants.count - 1 - rawIndex) : rawIndex
                } else {
                    let inside = isInsideHitRegion(value.location)
                    if showsCalloutPreview != (showsCallout && inside) {
                        showsCalloutPreview = showsCallout && inside
                    }
                }
            }
            .onEnded { value in
                holdTask?.cancel()
                holdTask = nil
                let pickedVariant = showsVariants && variants.indices.contains(chosen)
                let shouldType = pickedVariant || isInsideHitRegion(value.location)
                let typed = pickedVariant ? variants[chosen] : label
                isPressed = false
                showsVariants = false
                if shouldType {
                    type(typed)
                }
                if showsCallout, shouldType, !pickedVariant {
                    lingerTask = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(65))
                        guard !Task.isCancelled, !isPressed else { return }
                        showsCalloutPreview = false
                    }
                } else {
                    showsCalloutPreview = false
                }
            }
    }
}
