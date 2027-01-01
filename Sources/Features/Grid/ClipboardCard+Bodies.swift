// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

extension ClipboardCard {
    @ViewBuilder
    func cardContent(_ current: CardSpecimen) -> some View {
        switch current {
        case let .glyph(glyph):
            GlyphSpecimenView(specimen: glyph, scaleWidth: cardDimensions.width)
        case let .shortText(short):
            ShortTextSpecimenView(specimen: short, cardDimensions: cardDimensions, hasTitle: hasTopTitleSlot)
        case let .entity(entity):
            EntitySpecimenView(specimen: entity, cardDimensions: cardDimensions, hasTitle: hasTopTitleSlot)
        case let .table(table):
            TabularSpecimenView(table: table, cardDimensions: cardDimensions, hasTitle: hasTopTitleSlot)
        case let .structuredText(structured):
            StructuredTextSpecimenView(
                preview: structured, rawText: item.gridPreview, cardDimensions: cardDimensions,
                hasTitle: hasTopTitleSlot
            )
        case let .code(code) where !(item.isSVGSource && shownThumbnail != nil):
            CodeSpecimenView(specimen: code, cardDimensions: cardDimensions, hasTitle: hasTopTitleSlot)
        case let .hostFirstLink(link, shape):
            SmartLinkSpecimenView(
                display: link, shape: shape, cardDimensions: cardDimensions, hasTitle: hasTopTitleSlot
            )
        default:
            classicContent
        }
    }

    @ViewBuilder
    var classicContent: some View {
        switch item.type {
        case .image where item.sensitivity != nil: cardBody
        case .image: imageBody
        case .code where item.isSVGSource && shownThumbnail != nil: imageBody
        case .color: colorBody
        case .text where isGlyphCard: glyphBody
        case .url where urlOGImage != nil: urlImageBody
        default: cardBody
        }
    }

    var imageBody: some View {
        Color.clear
            .overlay {
                if let shown = shownThumbnail {
                    let img = shown.image
                    if shown.isAnimated {
                        AnimatedImageView(image: img, animates: playsAnimations)
                    } else {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    }
                } else {
                    Color.white.opacity(0.06)
                        .overlay {
                            Image(systemName: "photo")
                                .font(.system(size: 26))
                                .foregroundStyle(AdaptiveContrast.quiet(contrast))
                        }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    var colorBody: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(detectedColor ?? Color.purple.opacity(0.5))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
    }

    var isGlyphCard: Bool {
        item.type == .text && !isRenamingTitle && item.sensitivity == nil
            && CardPreviewText.isSingleGlyph(CardPreviewText.display(item.gridPreview))
    }

    var glyphBody: some View {
        Text(CardPreviewText.display(item.gridPreview))
            .scaledFont(size: bodySize(64), maxScale: 1.3)
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var paragraphBody: some View {
        let directionSource = item.isTemplate ? SnippetCardText.plain(item.gridPreview) : item.gridPreview
        let direction: LayoutDirection? = switch TextDirection.forClip(type: item.type, text: directionSource) {
        case .leftToRight: .leftToRight
        case .rightToLeft: .rightToLeft
        case nil: nil
        }
        return CardParagraphText(
            paragraphs: item.isTemplate
                ? CardPreviewText.paragraphs(SnippetCardText.withoutCutToken(item.gridPreview))
                .map { SnippetCardText.tinted($0, accent) }
                : CardPreviewText.paragraphs(item.gridPreview).map {
                    AttributedString(CardPreviewText.withBreakOpportunities($0))
                },
            fontSize: bodySize(item.type == .code ? 12 : 13),
            design: item.type == .code ? .monospaced : .default,
            budget: CardLayout.textBlockHeight(for: cardDimensions, hasTitle: hasTopTitleSlot),
            contentDirection: direction
        )
    }

    var emptyBodyPlaceholder: some View {
        Color.white.opacity(0.06)
            .overlay {
                Image(systemName: typeMeta.symbol)
                    .font(.title2)
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    var urlImageBody: some View {
        let over = pictureOverlay
        return ZStack(alignment: .bottomLeading) {
            Color.clear
                .overlay {
                    if let img = urlOGImage {
                        if urlOGImageIsAnimated {
                            AnimatedImageView(image: img, animates: playsAnimations)
                        } else {
                            Image(nsImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        }
                    }
                }
                .clipped()
            LinearGradient(
                stops: [
                    .init(color: surface.opacity(PictureScrim.topOpacity), location: 0),
                    .init(
                        color: surface.opacity(PictureScrim.headerBottomOpacity),
                        location: PictureScrim.linkScrimSolidStop
                    ),
                    .init(color: surface.opacity(0), location: 1)
                ],
                startPoint: .bottom,
                endPoint: .top
            )
            .frame(height: trimmedCustomTitle == nil && !isRenamingTitle ? 104 : 128)
            .frame(maxHeight: .infinity, alignment: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                if isRenamingInStandardCard {
                    renameOverlay
                        .foregroundStyle(over.ink)
                } else if let kicker = trimmedCustomTitle {
                    renameableTitleChip {
                        Text(kicker)
                            .scaledFont(size: 11, weight: .semibold, maxScale: 1.3)
                            .foregroundStyle(over.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                if let title = faceLinkTitle {
                    Text(title)
                        // Text size capped: fills a fixed-size card's image scrim. One step above the person's
                        // title, as on the rich link (ADR 0015).
                            .scaledFont(size: 12, weight: .semibold, maxScale: 1.3)
                            .foregroundStyle(over.ink.opacity(PictureScrim.nameOpacity))
                            .lineLimit(2)
                            .truncationMode(.tail)
                }
                HStack(spacing: 4) {
                    if let favicon = urlFavicon {
                        Image(nsImage: favicon)
                            .resizable()
                            .frame(width: 12, height: 12)
                            .clipShape(RoundedRectangle(cornerRadius: 2))
                    } else {
                        Image(systemName: "globe")
                            .font(.system(size: 10))
                            .foregroundStyle(over.ink.opacity(over.ageOpacity))
                    }
                    Text(LinkDisplay.siteName(item.ogSiteName, of: item.displayPreviewText) ?? item.displayPreviewText)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(over.ink.opacity(over.ageOpacity))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 30)
        }
    }
}
