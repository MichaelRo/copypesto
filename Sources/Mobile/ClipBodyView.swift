// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The clip's content in the detail view: selectable text, the picture, the link, the color. A covered clip shows its
/// mask (or, after Show, the start of its text) and nothing else.
struct ClipBodyView: View {
    let item: ClipboardItem
    let content: ClipContent?
    let concealment: CardConcealment
    let revealedText: String?
    var showsOpenLink = false
    /// The detail's in-place editor (ADR 0016), drawn where the text would be; a link keeps its title above it and a
    /// color its swatch.
    var textEditor: ClipTextEditor?
    var onTapImage: (() -> Void)?
    @Environment(MobileAppState.self) private var appState

    var body: some View {
        if concealment.isConcealed {
            covered
        } else if let revealedText {
            if let textEditor { textEditor } else { selectable(revealedText, monospaced: true) }
        } else {
            uncovered
        }
    }

    private var covered: some View {
        let privacy = appState.secretReveal.isCoveredForPrivacy(item.id)
        let summary = ClipSummary.make(item, concealment: concealment, coveredForPrivacy: privacy)
        return HStack {
            Label(summary.title, systemImage: item.sensitivityRaw != nil && !privacy ? "lock" : "eye.slash")
                .pestoQuiet()
            if privacy {
                Spacer()
                Button("Show") { appState.secretReveal.showUnderCover(item.id) }
            } else if concealment.isNSFWBlurred {
                Spacer()
                Button("Show") { appState.secretReveal.showNSFW(item.id) }
            }
        }
    }

    @ViewBuilder
    private var uncovered: some View {
        switch item.type {
        case .image:
            let thumbnail = ClipThumbnail(
                itemID: item.id, byteSize: item.byteSize, maxPixel: 2048,
                accessibilityText: PictureLabel.make(
                    width: item.pixelWidth, height: item.pixelHeight,
                    recognizedText: RecognizedText.hasText(item) ? item.displayPreviewText : nil
                )
            )
            .frame(maxWidth: .infinity, minHeight: 160)
            .clipShape(.rect(cornerRadius: 10))
            if let onTapImage {
                thumbnail
                    .contentShape(.rect)
                    .onTapGesture(perform: onTapImage)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint(Text("Opens full-screen zoomable preview."))
            } else {
                thumbnail
            }
        case .url:
            link
        case .color:
            color
        case .file:
            let urls = FileClip.urls(from: item.displayPreviewText)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(urls, id: \.self) { url in
                    HStack(spacing: 8) {
                        FileSpecimenIcon(
                            kind: QuickInsertCardFace.specimenIconKind(from: FileClip.visualKind(for: url)),
                            size: .widget
                        )
                        Text(DisplayTextSanitizer.stripBidiOverrides(url.lastPathComponent))
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                }
            }
        case .code:
            selectable(content?.plainText ?? item.displayPreviewText, monospaced: true)
        case .text:
            selectable(content?.plainText ?? item.displayPreviewText, monospaced: false)
        }
    }

    @ViewBuilder
    private var link: some View {
        if case let .link(url, text) = content {
            VStack(alignment: .leading, spacing: 6) {
                if let site = item.ogSiteName { Text(site).font(.caption).pestoQuiet() }
                let title = item.ogTitle ?? url.host() ?? text
                if showsOpenLink {
                    Text(title).font(.headline)
                    if case let .openInBrowser(destination) = LinkOpenPolicy.action(for: url.absoluteString) {
                        Link("Open Link", destination: destination)
                    }
                } else {
                    Link(title, destination: url).font(.headline)
                }
                selectable(text, monospaced: false)
                    .font(.subheadline)
            }
        } else {
            selectable(item.displayPreviewText, monospaced: false)
        }
    }

    private var color: some View {
        let text = item.gridPreview
        let parsed = ColorLiteralParser.color(fromWholeString: text)
        return VStack(alignment: .leading, spacing: 10) {
            if let parsed {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(red: parsed.red, green: parsed.green, blue: parsed.blue, opacity: parsed.alpha))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator) }
                    .frame(height: 120)
                    .accessibilityHidden(true)
            }
            selectable(text, monospaced: true)
        }
    }

    @ViewBuilder
    private func selectable(_ text: String, monospaced: Bool) -> some View {
        if let textEditor {
            textEditor
        } else {
            shown(text, monospaced: monospaced)
        }
    }

    private func shown(_ text: String, monospaced: Bool) -> some View {
        let detail = DetailText.make(text)
        return VStack(alignment: .leading, spacing: 8) {
            Text(detail.shown)
                .font(monospaced ? .body.monospaced() : .body)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if detail.isTruncated {
                Label("Showing the beginning only. Copy and Share use the whole text.", systemImage: "scissors")
                    .font(.footnote)
                    .pestoQuiet()
                    .accessibilityIdentifier(MobileAccessibilityID.truncatedTextNote)
            }
        }
    }
}
