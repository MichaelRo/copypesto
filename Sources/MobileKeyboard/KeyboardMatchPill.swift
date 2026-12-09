// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// A search match where a card has no room (ADR 0114): a capsule drawn like a letter key, as the system's suggestions
/// are, holding the clip's first line, or a picture's thumbnail and name. It does what a card does
/// (`KeyboardCardActions`), applied by its caller.
struct KeyboardMatchPill: View {
    let entry: QuickInsertEntry
    let height: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.pestoAccent) private var accent
    @State private var loadedPicture: KeyboardThumbnails.Picture?

    var body: some View {
        let dark = colorScheme == .dark
        let picture = KeyboardThumbnails.shared.cachedPicture(for: entry.id) ?? loadedPicture
        HStack(spacing: 6) {
            if entry.kind == .image {
                Group {
                    if let image = picture?.image {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        Image(systemName: "photo").foregroundStyle(.secondary)
                    }
                }
                .frame(width: height - 8, height: height - 8)
                .clipShape(.rect(cornerRadius: 4, style: .continuous))
                .accessibilityHidden(true)
            }
            Text(verbatim: title)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .frame(maxWidth: 180, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.leading, entry.kind == .image ? 4 : 12)
        .padding(.trailing, 12)
        .frame(height: height)
        .background {
            Capsule()
                .fill(KeyboardKeyStyle.fill(
                    isAccent: false, isFunction: false, pressed: false, dark: dark, accent: accent
                ))
                .shadow(color: KeyboardChrome.keyShadow(dark: dark), radius: 0, x: 0, y: 1)
        }
        .contentShape(Capsule())
        .task(id: entry.id) {
            guard entry.kind == .image, let data = entry.thumbnail,
                  KeyboardThumbnails.shared.cachedPicture(for: entry.id) == nil else { return }
            loadedPicture = await KeyboardThumbnails.shared.loadPicture(for: entry.id, data: data)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityHint(entry.kind == .image ? Text("Copies this picture") : Text("Inserts this clip"))
        .accessibilityAddTraits(.isButton)
    }

    private var title: String {
        let text = entry.kind == .image
            ? entry.customTitle ?? entry.recognizedText ?? String(localized: "Picture")
            : entry.label()
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        return line.trimmingCharacters(in: .whitespaces)
    }
}
