// SPDX-License-Identifier: MIT
import PestoExtensionCore
import PestoMobileUI
import SwiftUI

/// A compact Pesto clip card for the search page's `.strip` and `.inline` rows (ADR 0022): a continuous rounded card
/// using Pesto's card surface fill, subtle hairline border, and kind cue (thumbnail, snippet, link, or color), while
/// preserving the keyboard's exact configured height.
struct KeyboardMatchPill: View {
    let entry: QuickInsertEntry
    let height: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.pestoAccent) private var accent
    @Environment(\.pestoCardFill) private var themeCardFill
    @State private var loadedImage: UIImage?

    var body: some View {
        let dark = colorScheme == .dark
        let isStrip = height >= 40
        let cornerRadius: CGFloat = isStrip ? 10 : 8
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let image = KeyboardThumbnails.shared.cachedSmallImage(for: entry.id) ?? loadedImage
        HStack(spacing: 6) {
            leadingGlyph(image: image, isStrip: isStrip)
            Text(verbatim: title)
                .font(isStrip ? .caption.weight(.medium) : .subheadline)
                .foregroundStyle(.primary)
                .lineLimit(isStrip ? 2 : 1)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: isStrip ? 176 : 156, alignment: .leading)
                .fixedSize(horizontal: !isStrip, vertical: false)
            if entry.kind == .image {
                Image(systemName: "doc.on.doc")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, entry.kind == .image ? 4 : 10)
        .padding(.trailing, 10)
        .frame(height: height)
        .background { cardBackground(shape: shape, dark: dark) }
        .contentShape(shape)
        .task(id: entry.id) {
            guard entry.kind == .image,
                  KeyboardThumbnails.shared.cachedSmallImage(for: entry.id) == nil else { return }
            loadedImage = await KeyboardThumbnails.shared.loadSmallImage(for: entry)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: CardPreviewText.spokenExcerpt(title)))
        .accessibilityHint(entry.kind == .image ? Text("Copies this picture") : Text("Inserts this clip"))
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func leadingGlyph(image: UIImage?, isStrip: Bool) -> some View {
        if entry.kind == .image {
            Group {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                }
            }
            .frame(width: height - 8, height: height - 8)
            .clipShape(.rect(cornerRadius: isStrip ? 6 : 5, style: .continuous))
            .accessibilityHidden(true)
        } else if entry.expandsOnInsert || entry.section == .snippets {
            Image(systemName: "text.insert")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(accent)
                .accessibilityHidden(true)
        } else if entry.kind == .url {
            Image(systemName: "link")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(accent)
                .accessibilityHidden(true)
        }
    }

    private func cardBackground(shape: RoundedRectangle, dark: Bool) -> some View {
        let fill = themeCardFill ?? Color(uiColor: dark ? .secondarySystemBackground : .systemBackground)
        return shape
            .fill(fill)
            .overlay {
                shape.strokeBorder(Color.primary.opacity(dark ? 0.14 : 0.09), lineWidth: 0.75)
            }
            .shadow(color: KeyboardChrome.keyShadow(dark: dark), radius: 0, x: 0, y: 1)
    }

    private var title: String {
        let text = entry.kind == .image
            ? entry.customTitle ?? entry.recognizedText ?? String(localized: "Picture")
            : entry.label()
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        return line.trimmingCharacters(in: .whitespaces)
    }
}
