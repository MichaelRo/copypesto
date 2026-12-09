// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The clip in the Clip window, drawn as its card on the shelf (ADR 0118): the card's fill, hairline and shadow, the
/// color's tab and wash, an accent ring while the text has the keyboard, and the card's facts in its foot with Make
/// Snippet at the end.
struct ClipWindowCard<Content: View>: View {
    let item: ClipboardItem?
    let isFocused: Bool
    let facts: String?
    let snippetTitle: LocalizedStringKey?
    let onSnippet: () -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var systemDifferentiate
    @Environment(\.differentiateWithoutColorOverride) private var differentiateOverride

    private static var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, 12)
                .padding(.top, 14)
                .padding(.bottom, 8)
            if facts != nil || snippetTitle != nil { foot }
        }
        .background {
            ZStack {
                Self.shape.adaptiveCardFill()
                if let markTint { Self.shape.fill(markTint) }
            }
        }
        .overlay(alignment: .topLeading) { markTab }
        .clipShape(Self.shape)
        .overlay(Self.shape.strokeBorder(.primary.opacity(0.10), lineWidth: 0.5))
        .overlay(Self.shape.strokeBorder(accent, lineWidth: isFocused ? 2 : 0).padding(-2))
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.08), radius: 6, y: 2)
        .animation(Motion.animation(.pestoQuick), value: isFocused)
    }

    private var foot: some View {
        HStack(spacing: 6) {
            if let item {
                SourceAppIconView(bundleID: item.sourceBundleID, appName: item.sourceAppName, size: 14)
            }
            if let facts {
                Text(facts)
                    .font(.caption)
                    .foregroundStyle(Color.primary.opacity(contrast == .increased ? 1 : 0.72))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 8)
            if let snippetTitle {
                Button(snippetTitle, action: onSnippet)
                    .buttonStyle(.pestoLink)
                    .font(.caption)
                    .accessibilityIdentifier(AccessibilityID.clipInspectorMakeSnippet)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .overlay(alignment: .top) { Divider().padding(.horizontal, 12) }
    }

    // MARK: Mark

    private var markDisplay: CardMarkDisplay? {
        CardMarkDisplay(
            mark: item?.mark, differentiateWithoutColor: differentiateOverride ?? systemDifferentiate,
            contrast: contrast
        )
    }

    private var markStyle: MarkStyle? {
        guard let item else { return nil }
        return MarkStyle.decide(
            choice: .both,
            kind: MarkStyle.kind(type: item.type, showsPicture: item.type == .image),
            isSelected: false, isCovered: false,
            accessibility: .init(
                increaseContrast: contrast == .increased,
                differentiateWithoutColor: differentiateOverride ?? systemDifferentiate
            )
        )
    }

    private var markTint: Color? {
        guard let markDisplay, markStyle?.showsTint == true else { return nil }
        let dark = colorScheme == .dark
        return markDisplay.fill(dark: dark).opacity(MarkStyle.tintAlpha(dark: dark))
    }

    @ViewBuilder
    private var markTab: some View {
        if let markDisplay, markStyle?.showsTab == true {
            CardMarkTab(display: markDisplay, separator: nil)
        }
    }
}
