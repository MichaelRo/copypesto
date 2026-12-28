// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// `revision` is a stored value so the face is drawn again when the storage actor changes the clip: a change merged
/// into this context does not notify the views that read the model, and every other input here would compare equal.
struct ClipCardFace: View {
    let item: ClipboardItem
    let face: CardFace
    let media: CardMediaState
    let width: CGFloat
    var height: CGFloat?
    let revision: ClipCard.Revision
    var playsAnimation = false
    var inCollection = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.pestoAccent) private var accent

    /// False under the screen-share cover and Hide Clip Contents, which show no title of any kind (ADR 0015).
    var showsPersonTitle = true

    private var isConcealed: Bool {
        if case .covered = face { return true }
        return false
    }

    private var bodyText: AttributedString {
        CardBodyText.make(item.gridPreview, isSnippet: item.isTemplate, accent: accent)
    }

    private var bodyParagraphs: [AttributedString] {
        CardBodyText.paragraphs(item.gridPreview, isSnippet: item.isTemplate, accent: accent)
    }

    private var titles: (kicker: String?, pageTitle: String?) {
        CardFace.faceTitles(
            type: item.type,
            isConcealed: isConcealed,
            showsPersonTitle: showsPersonTitle,
            customTitle: item.customTitle,
            ogTitle: item.ogTitle
        )
    }

    private var showsCustomTitleOnFace: Bool {
        CardFace.showsCustomTitleOnFace(showsPersonTitle: showsPersonTitle, customTitle: item.customTitle)
    }

    var body: some View {
        let metrics = CardMetrics(width: width, height: height, typeSize: typeSize)
        let page = titles.pageTitle
        let title = titles.kicker
        let showsTitleInBody = title != nil
        let directionText = item.isTemplate ? SnippetCardText.plain(item.gridPreview) : item.gridPreview
        let contentDirection = CardBodyText.direction(for: item.type, text: directionText)
        switch face {
        case let .covered(isSecret):
            CoveredCardFace(item: item, isSecret: isSecret, title: title, hidesTitle: !showsPersonTitle)
        case .shownSecret:
            framed(title: title) {
                SecretShownBody(item: item, text: media.revealedText, metrics: metrics, hasTitle: showsTitleInBody)
            }
        case .shownSecretPicture:
            ZStack(alignment: .topTrailing) {
                PictureCardFace(
                    image: media.picture?.image, fit: .fit, pixelSize: item.pixelSize,
                    backdrop: PictureBackdrop.decide(
                        hasTransparency: item.metadata.pictureSignals?.hasTransparency == true
                    ),
                    animation: nil,
                    title: title
                ) {
                    ItemFootLineView(item: item, onPicture: true, trailingMark: item.sensitivity?.badgeLabel)
                }
                HidePictureButton(id: item.id)
            }
        case let .picture(fit, isAnimated):
            PictureCardFace(
                image: media.picture?.image, fit: fit, pixelSize: item.pixelSize,
                backdrop: PictureBackdrop.decide(
                    hasTransparency: item.metadata.pictureSignals?.hasTransparency == true
                ),
                animation: playsAnimation ? media.picture?.animation : nil,
                title: title
            ) {
                ItemFootLineView(
                    item: item, onPicture: true, showsGIF: isAnimated, showsTitleOnFace: showsCustomTitleOnFace
                )
            }
        case .linkPicture:
            let linkText = CardPreviewText.display(item.gridPreview).trimmingCharacters(in: .whitespacesAndNewlines)
            let linkSubtitle = LinkDisplay.siteName(CardTitles.clean(item.ogSiteName), of: item.gridPreview)
                ?? (linkText.isEmpty ? nil : linkText)
            // The kicker leads and the page title is the caption under it; with no kicker the page title leads.
            PictureCardFace(
                image: media.linkPicture,
                fit: .fill,
                animation: playsAnimation ? media.linkAnimation : nil,
                title: title ?? page,
                caption: title == nil ? nil : page,
                subtitle: linkSubtitle
            ) {
                ItemFootLineView(
                    item: item,
                    onPicture: true,
                    showsGIF: media.isLinkAnimated,
                    showsTitleOnFace: showsCustomTitleOnFace
                )
            }
        case let .color(fill, ink):
            ColorCardFace(
                text: item.gridPreview, fill: fill, ink: ink, metrics: metrics, title: title
            ) {
                ItemFootLineView(
                    item: item, ink: ink == .white ? .white : .black, showsTitleOnFace: showsCustomTitleOnFace
                )
            }
        case .glyph:
            framed(title: title) {
                GlyphBody(text: CardPreviewText.display(item.cardText), metrics: metrics)
            }
        case let .largeText(points):
            framed(title: title) {
                LargeTextBody(
                    text: bodyText,
                    points: points,
                    metrics: metrics,
                    contentDirection: contentDirection
                )
            }
        case let .link(link):
            framed(title: title) {
                LinkBody(link: link, metrics: metrics, hasTitle: showsTitleInBody, pageTitle: page)
            }
        case .code:
            framed(title: title) {
                PlainTextBody(
                    text: bodyText, isCode: true, metrics: metrics, hasTitle: showsTitleInBody,
                    contentDirection: .leftToRight
                )
            }
        case .file:
            framed(title: title) {
                FileBody(
                    preview: item.gridPreview,
                    hasTitle: showsTitleInBody,
                    isRemote: item.isRemote || item.syncOrigin != nil
                )
            }
        case .text:
            framed(title: title) {
                PlainTextBody(
                    text: bodyText,
                    paragraphs: bodyParagraphs,
                    isCode: false,
                    metrics: metrics,
                    hasTitle: showsTitleInBody,
                    contentDirection: contentDirection
                )
            }
        }
    }

    private func framed(title: String?, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: CardMetrics.footGap) {
            VStack(alignment: .leading, spacing: CardMetrics.titleGap) {
                if let title {
                    Text(title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.primary.opacity(0.95))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                content()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            ItemFootLineView(item: item, showsTitleOnFace: showsCustomTitleOnFace)
        }
        .padding(CardMetrics.inset)
    }
}
