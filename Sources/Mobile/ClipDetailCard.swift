// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The clip in the detail as the Pesto card it is in the grid (ADR 0016): the theme's card fill, 12 pt continuous
/// corners, a hairline and a soft shadow, its color's tab and wash as the grid draws them, with its facts once at its
/// foot. The ring turns the accent while its text is being typed into, the one sign of editing on the page.
struct ClipDetailCard<Content: View>: View {
    let item: ClipboardItem
    let isShown: Bool
    var isActive = false
    var fillsEdges = false
    @ViewBuilder let content: () -> Content

    @Environment(MobileAppState.self) private var appState
    @Environment(\.pestoAccent) private var accent
    @Environment(\.pestoCardFill) private var themeCardFill
    @Environment(\.pestoSurface) private var surface
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.differentiateWithoutColorOverride) private var differentiateWithoutColorOverride

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: CardGridLayout.cornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 12) {
            content()
            foot
                .padding(.horizontal, fillsEdges ? 14 : 0)
                .padding(.bottom, fillsEdges ? 12 : 0)
        }
        .padding(fillsEdges ? 0 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipShape(shape)
        .background {
            shape.fill(themeCardFill ?? (colorScheme == .dark ? Color.white.opacity(0.10) : .white))
                .overlay {
                    if let markDisplay, markStyle.showsTint {
                        let dark = colorScheme == .dark
                        shape.fill(CardMarkDot.fill(markDisplay, dark: dark).opacity(MarkStyle.tintAlpha(dark: dark)))
                    }
                }
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.24 : 0.08), radius: 4, y: 2)
        }
        // As on the grid card, a picture or a color keeps the tab apart by a line of the ground.
        .overlay(alignment: .topLeading) {
            if let markDisplay, markStyle.showsTab {
                CardMarkTab(
                    display: markDisplay, separator: item.type == .image || item.type == .color ? surface : nil
                )
            }
        }
        .overlay {
            shape.strokeBorder(
                isActive ? accent : Color.primary.opacity(contrast == .increased ? 0.45 : 0.14),
                lineWidth: isActive ? 1.5 : 0.75
            )
        }
        .animation(Motion.animation(.pestoQuick), value: isActive)
    }

    private var differentiates: Bool {
        differentiateWithoutColorOverride ?? differentiateWithoutColor
    }

    private var markDisplay: CardMarkDisplay? {
        CardMarkDisplay(
            mark: item.mark, differentiateWithoutColor: differentiates, increaseContrast: contrast == .increased
        )
    }

    private var markStyle: MarkStyle {
        ClipPropertyChips.cardMarkStyle(
            type: item.type, isShown: isShown,
            accessibility: .init(increaseContrast: contrast == .increased, differentiateWithoutColor: differentiates)
        )
    }

    private var foot: some View {
        let entry = isShown ? appState.sourceApps.entry(for: item.sourceAppLook.bundleID) : nil
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let entry, let icon = ItemFootLineView.icon(entry, catalogRevision: appState.sourceApps.revision) {
                Image(uiImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 16, height: 16)
                    .clipShape(.rect(cornerRadius: 4, style: .continuous))
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                    .accessibilityHidden(true)
            }
            Text(ClipDetailFoot.text(
                for: item, isShown: isShown, peerDeviceNames: appState.peerDeviceNames, sourceApp: entry
            ))
            .font(.caption)
            .pestoQuiet()
        }
        .accessibilityElement(children: .combine)
    }
}
