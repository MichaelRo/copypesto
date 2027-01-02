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
    var collectionBadge: CardCollectionBadge?
    @Environment(\.cardPickReserve) private var pickReserve
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorScheme) private var colorScheme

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
            CoveredCardFace(
                item: item,
                isSecret: isSecret,
                title: title,
                hidesTitle: !showsPersonTitle,
                collectionBadge: collectionBadge
            )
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
                    ItemFootLineView(
                        item: item,
                        onPicture: true,
                        trailingMark: item.sensitivity?.badgeLabel,
                        collectionBadge: collectionBadge
                    )
                }
                if pickReserve == 0 { HidePictureButton(id: item.id) }
            }
        case let .picture(fit, isAnimated):
            let signals = item.metadata.pictureSignals
            let needsMatte = fit == .fit && signals?.needsAdaptiveMatte(onDarkCard: colorScheme == .dark) == true
            PictureCardFace(
                image: media.picture?.image, fit: fit, pixelSize: item.pixelSize,
                backdrop: PictureBackdrop.decide(hasTransparency: signals?.hasTransparency == true),
                backdropImage: media.picture?.backdrop,
                needsAdaptiveMatte: needsMatte,
                animation: playsAnimation ? media.picture?.animation : nil,
                title: title
            ) {
                ItemFootLineView(
                    item: item,
                    onPicture: true,
                    showsGIF: isAnimated,
                    showsTitleOnFace: showsCustomTitleOnFace,
                    collectionBadge: collectionBadge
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
                    showsTitleOnFace: showsCustomTitleOnFace,
                    collectionBadge: collectionBadge
                )
            }
        case let .color(fill, ink):
            let resolvedInk = ColorCardFace<AnyView>.resolvedInk(for: fill, fallback: ink, isDark: colorScheme == .dark)
            ColorCardFace(
                text: item.gridPreview, fill: fill, ink: resolvedInk, metrics: metrics, title: title
            ) {
                ItemFootLineView(
                    item: item,
                    ink: resolvedInk == .white ? .white : .black,
                    showsTitleOnFace: showsCustomTitleOnFace,
                    collectionBadge: collectionBadge
                )
            }
        case let .glyph(glyph):
            framed(title: title) {
                MobileGlyphSpecimenView(specimen: glyph, metrics: metrics)
            }
        case let .shortText(short):
            framed(title: title) {
                MobileShortTextSpecimenView(specimen: short, metrics: metrics, hasTitle: showsTitleInBody)
            }
        case let .entity(entity):
            framed(title: title) {
                MobileEntitySpecimenView(specimen: entity, metrics: metrics)
            }
        case let .table(table):
            framed(title: title) {
                MobileTabularView(table: table, metrics: metrics)
            }
        case let .structuredText(structured):
            framed(title: title) {
                MobileStructuredTextView(
                    preview: structured, rawText: item.gridPreview, metrics: metrics, hasTitle: showsTitleInBody
                )
            }
        case let .link(link, shape):
            framed(title: title) {
                MobileSmartLinkView(
                    display: link, shape: shape, metrics: metrics, hasTitle: showsTitleInBody, pageTitle: page
                )
            }
        case let .code(code):
            framed(title: title) {
                MobileCodeSpecimenView(specimen: code, metrics: metrics, hasTitle: showsTitleInBody)
            }
        case .file:
            framed(title: title) {
                FileBody(
                    preview: item.gridPreview,
                    hasTitle: showsTitleInBody,
                    isRemote: item.isRemote || item.syncOrigin != nil,
                    isNarrow: metrics.isNarrowCard
                )
            }
        case .text:
            framed(title: title) {
                if item.isTemplate {
                    MobileSnippetSpecimenView(rawText: item.gridPreview, metrics: metrics, hasTitle: showsTitleInBody)
                } else {
                    let raw = item.gridPreview
                    if !metrics.isSearchCompact, raw.contains(where: \.isNewline) {
                        let paragraphs = bodyParagraphs
                        PlainTextBody(
                            text: paragraphs.count > 1 ? (paragraphs.first ?? AttributedString()) : bodyText,
                            paragraphs: paragraphs.count > 1 ? paragraphs : [],
                            isCode: false,
                            metrics: metrics,
                            hasTitle: showsTitleInBody,
                            contentDirection: contentDirection
                        )
                    } else {
                        PlainTextBody(
                            text: bodyText,
                            paragraphs: [],
                            isCode: false,
                            metrics: metrics,
                            hasTitle: showsTitleInBody,
                            contentDirection: contentDirection
                        )
                    }
                }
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
            .padding(.trailing, pickReserve)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            ItemFootLineView(item: item, showsTitleOnFace: showsCustomTitleOnFace, collectionBadge: collectionBadge)
        }
        .padding(CardMetrics.inset)
    }
}
