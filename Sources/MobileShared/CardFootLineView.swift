// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit

/// The line of facts at a card's foot: where the clip came from and its age, then its pin, collection, or badge.
/// On a picture it sits on a pill of the card's own ground; on a color it is the fill's ink.
struct CardFootLineView: View {
    let line: CardFootLine
    var isPinned = false
    var collectionBadge: CardCollectionBadge?
    var onPicture = false
    var ink: Color?
    var showsGIF = false
    var trailingMark: String?
    var trailingSymbol: String?
    /// The source app's icon, when this device knows it (ADR 0013); it takes the place of the line's symbol.
    var appIcon: UIImage?
    /// The person's mark (ADR 0015), drawn before the pin.
    var mark: CardMarkDisplay?
    @Environment(\.pestoSurface) private var surface
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 6) {
            lead(line).modifier(PillGround(isOn: onPicture))
            Spacer(minLength: 4)
            if showsGIF {
                Text(verbatim: "GIF").font(.caption2.weight(.semibold)).modifier(PillGround(isOn: onPicture))
            }
            if let mark {
                CardMarkDot(display: mark, ring: onPicture ? surface : ink ?? surface)
                    .modifier(PillGround(isOn: onPicture))
            }
            marks.modifier(PillGround(isOn: onPicture && hasMarks))
        }
        .scaledFont(size: 11.5, maxScale: 1.25)
        .foregroundStyle(ink ?? AdaptiveContrast.quiet(contrast))
        .lineLimit(1)
        .accessibilityHidden(true)
    }

    private func lead(_ line: CardFootLine) -> some View {
        HStack(spacing: 4) {
            if let appIcon {
                Image(uiImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 16, height: 16)
                    .clipShape(.rect(cornerRadius: 4, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    }
            } else if let symbol = line.symbol {
                Image(systemName: symbol).imageScale(.small)
            }
            ViewThatFits(in: .horizontal) {
                ForEach(line.texts, id: \.self) { Text($0) }
                Text(verbatim: "")
            }
        }
    }

    private var hasMarks: Bool {
        isPinned || collectionBadge != nil || trailingMark != nil || trailingSymbol != nil
    }

    @ViewBuilder
    private var marks: some View {
        if hasMarks {
            HStack(spacing: 4) {
                if let trailingMark { Text(trailingMark).font(.caption2.weight(.semibold)) }
                if let trailingSymbol {
                    Image(systemName: trailingSymbol).imageScale(.small)
                }
                if isPinned { Image(systemName: "pin.fill").imageScale(.small) }
                if let badge = collectionBadge {
                    collectionGlyph(badge)
                }
            }
        }
    }

    /// Quiet monochrome footer symbol (matching macOS card footers and keeping per-app glows & color marks
    /// uncontested).
    @ViewBuilder
    private func collectionGlyph(_ badge: CardCollectionBadge) -> some View {
        if CollectionSymbol.isEmoji(badge.symbol) {
            CollectionIcon(symbol: badge.symbol)
                .scaledFont(size: 12, maxScale: 1.2)
        } else {
            CollectionIcon(symbol: badge.symbol)
                .scaledFont(size: 11, weight: .semibold, maxScale: 1.2)
        }
    }

    static let device: CardFootLine.Device = UIDevice.current.userInterfaceIdiom == .pad
        ? .init(name: String(localized: "iPad"), symbol: "ipad")
        : .init(name: String(localized: "iPhone"), symbol: "iphone")
}

private struct PillGround: ViewModifier {
    let isOn: Bool
    @Environment(\.pestoSurface) private var surface
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        if isOn {
            content
                .foregroundStyle(.primary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(surface.opacity(PictureScrim.pillOpacity), in: .capsule)
                .overlay(Capsule().strokeBorder(
                    Color.primary.opacity(contrast == .increased ? 0.32 : 0.14),
                    lineWidth: contrast == .increased ? 1 : 0.5
                ))
        } else {
            content
        }
    }
}
