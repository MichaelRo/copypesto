// SPDX-License-Identifier: MIT
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif
import SwiftUI
import UIKit

/// The line of facts at a card's foot: where the clip came from and its age, then its pin, collection, or badge.
/// On a picture it sits on a pill of the card's own ground; on a color it is the fill's ink.
public struct CardFootLineView: View {
    public let line: CardFootLine
    public var isPinned = false
    public var collectionBadge: CardCollectionBadge?
    public var onPicture = false
    public var ink: Color?
    public var showsGIF = false
    public var trailingMark: String?
    public var trailingSymbol: String?
    /// The source app's icon, when this device knows it (ADR 0013); it takes the place of the line's symbol.
    public var appIcon: UIImage?
    /// The person's mark (ADR 0015), drawn before the pin.
    public var mark: CardMarkDisplay?
    @Environment(\.pestoSurface) private var surface
    @Environment(\.colorSchemeContrast) private var contrast

    public init(
        line: CardFootLine,
        isPinned: Bool = false,
        collectionBadge: CardCollectionBadge? = nil,
        onPicture: Bool = false,
        ink: Color? = nil,
        showsGIF: Bool = false,
        trailingMark: String? = nil,
        trailingSymbol: String? = nil,
        appIcon: UIImage? = nil,
        mark: CardMarkDisplay? = nil
    ) {
        self.line = line
        self.isPinned = isPinned
        self.collectionBadge = collectionBadge
        self.onPicture = onPicture
        self.ink = ink
        self.showsGIF = showsGIF
        self.trailingMark = trailingMark
        self.trailingSymbol = trailingSymbol
        self.appIcon = appIcon
        self.mark = mark
    }

    public var body: some View {
        HStack(spacing: 6) {
            lead(line)
                .modifier(PillGround(isOn: onPicture))
                .layoutPriority(0)
            Spacer(minLength: 4)
            if showsGIF {
                Text(verbatim: "GIF")
                    .font(.caption2.weight(.semibold))
                    .fixedSize(horizontal: true, vertical: false)
                    .modifier(PillGround(isOn: onPicture))
                    .layoutPriority(1)
            }
            if let mark {
                CardMarkDot(display: mark, ring: onPicture ? surface : ink ?? surface)
                    .fixedSize(horizontal: true, vertical: false)
                    .modifier(PillGround(isOn: onPicture))
                    .layoutPriority(1)
            }
            marks
                .fixedSize(horizontal: true, vertical: false)
                .modifier(PillGround(isOn: onPicture && hasMarks))
                .layoutPriority(1)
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
            footText(line.texts)
        }
    }

    @ViewBuilder
    private func footText(_ texts: [String]) -> some View {
        if texts.count == 1, let only = texts.first, !only.isEmpty {
            Text(only).truncationMode(.tail)
        } else if !texts.isEmpty {
            FootTextLayout {
                ForEach(Array(texts.enumerated()), id: \.offset) { _, candidate in
                    Text(candidate).truncationMode(.tail)
                }
            }
            .clipped()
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

    public static let device: CardFootLine.Device = UIDevice.current.userInterfaceIdiom == .pad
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

/// Single-pass footer text picker (X3): measures each candidate once, picks the first that fits `bounds.width`, and
/// truncates `texts.last` inside `bounds.width` if none fits—avoiding `ViewThatFits`, horizontal overflow, and
/// orphaned ` · ` separators.
private struct FootTextLayout: Layout {
    struct Cache {
        var sizes: [CGSize] = []
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache(sizes: subviews.map { $0.sizeThatFits(.unspecified) })
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        if cache.sizes.count != subviews.count { updateCache(&cache, subviews: subviews) }
        guard !subviews.isEmpty else { return .zero }
        let available = proposal.width ?? .infinity
        if let match = chosenIndex(availableWidth: available, sizes: cache.sizes) {
            return cache.sizes[match]
        }
        return subviews[subviews.count - 1].sizeThatFits(
            ProposedViewSize(width: available.isFinite ? max(0, available) : nil, height: proposal.height)
        )
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        if cache.sizes.count != subviews.count { updateCache(&cache, subviews: subviews) }
        guard !subviews.isEmpty else { return }
        let offscreen = CGPoint(x: bounds.maxX + 10_000, y: bounds.midY)
        let match = chosenIndex(availableWidth: bounds.width, sizes: cache.sizes)
        let winner = match ?? (subviews.count - 1)
        for idx in subviews.indices {
            if idx == winner {
                let proposal: ProposedViewSize = match != nil
                    ? ProposedViewSize(cache.sizes[idx])
                    : ProposedViewSize(width: max(0, bounds.width), height: bounds.height)
                let placedSize = subviews[idx].sizeThatFits(proposal)
                let y = bounds.midY - placedSize.height / 2
                subviews[idx].place(at: CGPoint(x: bounds.minX, y: y), proposal: proposal)
            } else {
                subviews[idx].place(at: offscreen, proposal: .zero)
            }
        }
    }

    private func chosenIndex(availableWidth: CGFloat, sizes: [CGSize]) -> Int? {
        sizes.indices.first { sizes[$0].width <= availableWidth + 0.5 }
    }
}
