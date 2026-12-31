// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The cover over a card hidden for a screen share or by the content filter. It takes `CoverFacts` and, for the content
/// filter's blur only, the person's own title, so no other fact about the clip can be drawn here (ADR 0003; the
/// person's mark is one of them, ADR 0015, and their title the other, ADR 0015).
struct CoveredCardFace<TitleEditor: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var systemDifferentiateWithoutColor
    @Environment(\.differentiateWithoutColorOverride) private var differentiateWithoutColorOverride
    @Environment(\.pestoSurface) private var surface
    let facts: CoverFacts
    let cornerRadius: CGFloat
    /// The accent while the card is focused or part of the selection, so the cover does not hide the ring under it.
    let ringColor: Color?
    /// Why the card is covered, when it is not a screen share ("Sensitive content" for the content filter).
    var note: String?
    /// The person's title, passed only where `CardConcealment.showsPersonTitle` allows it: never for a screen share.
    var title: String?
    var isRenaming = false
    var onBeginRename: (() -> Void)?
    let show: () -> Void
    @ViewBuilder var titleEditor: () -> TitleEditor

    init(
        facts: CoverFacts,
        cornerRadius: CGFloat,
        ringColor: Color?,
        note: String? = nil,
        title: String? = nil,
        isRenaming: Bool = false,
        onBeginRename: (() -> Void)? = nil,
        show: @escaping () -> Void,
        @ViewBuilder titleEditor: @escaping () -> TitleEditor
    ) {
        self.facts = facts
        self.cornerRadius = cornerRadius
        self.ringColor = ringColor
        self.note = note
        self.title = title
        self.isRenaming = isRenaming
        self.onBeginRename = onBeginRename
        self.show = show
        self.titleEditor = titleEditor
    }

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(Color.opaqueSurface)
            .overlay { RoundedRectangle(cornerRadius: cornerRadius).adaptiveMaterialFill() }
            .overlay(alignment: .bottomLeading) { foot }
            .overlay(alignment: .topLeading) {
                if let markDisplay { CardMarkTab(display: markDisplay, separator: nil) }
            }
            .overlay { centre }
            .overlay(alignment: .topLeading) { kicker }
            .overlay {
                if let ringColor {
                    RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(ringColor, lineWidth: 1.5)
                }
            }
    }

    /// The number and the age, at the foot where every other card keeps its line of facts (ADR 0015). Never the app:
    /// ADR 0003 allows the cover three facts, and ADR 0015 the mark.
    private var foot: some View {
        HStack(spacing: 6) {
            if let number = facts.numberLabel {
                Keycap(symbol: number, size: .compact)
            }
            Text(facts.age)
                .font(.caption2.weight(.medium))
                .foregroundStyle(AdaptiveContrast.quiet(contrast))
            Spacer(minLength: 0)
            if let markDisplay {
                CardMarkDot(display: markDisplay, ring: surface)
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private var kicker: some View {
        if isRenaming {
            titleEditor()
                .padding(.horizontal, 10)
                .padding(.top, CardLayout.contentTopInset)
        } else if let title {
            RenameableTitle(isActive: onBeginRename != nil, rename: { onBeginRename?() }, content: {
                Text(title)
                    .scaledFont(size: 12, weight: .semibold, maxScale: 1.2)
                    .foregroundStyle(.primary.opacity(0.95))
                    .lineLimit(1)
                    .truncationMode(.tail)
            })
            .padding(.horizontal, 10)
            .padding(.top, CardLayout.contentTopInset)
        }
    }

    private var markDisplay: CardMarkDisplay? {
        CardMarkDisplay(
            mark: facts.mark,
            differentiateWithoutColor: differentiateWithoutColorOverride ?? systemDifferentiateWithoutColor,
            contrast: contrast
        )
    }

    private var centre: some View {
        VStack(spacing: 6) {
            Image(systemName: "eye.slash.fill")
                .font(.title)
            Text(facts.kind)
                .font(.caption2.weight(.medium))
            if let note {
                Text(note).font(.caption2)
            }
            Button(action: show) {
                Text("Show")
                    .padding(.horizontal, 10)
                    .frame(minHeight: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pestoLink)
            .font(.caption2)
            .help("Show this clip. Return or a double click pastes it without showing it.")
        }
        .pestoQuiet()
    }
}

extension CoveredCardFace where TitleEditor == EmptyView {
    init(
        facts: CoverFacts,
        cornerRadius: CGFloat,
        ringColor: Color?,
        note: String? = nil,
        title: String? = nil,
        show: @escaping () -> Void
    ) {
        self.init(
            facts: facts,
            cornerRadius: cornerRadius,
            ringColor: ringColor,
            note: note,
            title: title,
            show: show,
            titleEditor: { EmptyView() }
        )
    }
}
