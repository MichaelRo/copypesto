// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

extension ClipDetailView {
    @ViewBuilder
    func similarClipsSection(for item: ClipboardItem, concealment: CardConcealment) -> some View {
        let candidates = safeSimilarItems()
        if !concealment.isConcealed, !appState.isHistoryLocked, isSimilarAnchorEligible(item), !candidates.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text("Similar Clips")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        saveAsSnippetButton
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Similar Clips")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityAddTraits(.isHeader)
                        saveAsSnippetButton
                    }
                }
                ForEach(candidates, id: \.id) { match in
                    let matchConcealment = appState.secretReveal.concealment(for: match)
                    let summary = ClipSummary.make(match, concealment: matchConcealment)
                    Button {
                        library.open(match.id)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: match.type.presentation.symbolName)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(summary.title)
                                    .font(.callout)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                if let detail = summary.detail {
                                    Text(detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .background(
                            .quaternary.opacity(0.4),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .accessibilityIdentifier(MobileAccessibilityID.similarClipsSection)
        }
    }

    private func safeSimilarItems() -> [ClipboardItem] {
        similarIDs.compactMap { id in
            guard let candidate = store.item(for: id),
                  !candidate.analysisPending,
                  candidate.sensitivityRaw == nil,
                  !candidate.isNSFW,
                  !appState.secretReveal.concealment(for: candidate).isConcealed else { return nil }
            return candidate
        }
    }

    @ViewBuilder
    private var saveAsSnippetButton: some View {
        if let proposal = familyProposal {
            Button("Save as Snippet\u{2026}", systemImage: "curlybraces") {
                library.beginNewSnippet(initialText: proposal)
            }
            .font(.footnote)
        }
    }

    private func isSimilarAnchorEligible(_ item: ClipboardItem) -> Bool {
        !item.analysisPending && item.sensitivityRaw == nil && !item.isNSFW
            && (item.type == .text || item.type == .code)
    }

    func loadSimilarClips(for item: ClipboardItem) async {
        guard !appState.isHistoryLockedNow(),
              isSimilarAnchorEligible(item),
              !appState.secretReveal.concealment(for: item).isConcealed,
              let service = appState.storageService else
        {
            similarIDs = []
            familyProposal = nil
            return
        }
        let matches = await service.lookalikes(of: item.id)
        guard !Task.isCancelled,
              !appState.isHistoryLockedNow(),
              isSimilarAnchorEligible(item),
              !appState.secretReveal.concealment(for: item).isConcealed else
        {
            similarIDs = []
            familyProposal = nil
            return
        }
        let safeMatches: [ClipboardItem] = matches.compactMap { match in
            guard let candidate = store.item(for: match.id),
                  !candidate.analysisPending,
                  candidate.sensitivityRaw == nil,
                  !candidate.isNSFW,
                  !appState.secretReveal.concealment(for: candidate).isConcealed else { return nil }
            return candidate
        }
        similarIDs = Array(safeMatches.prefix(5).map(\.id))
        let texts = [item.displayPreviewText] + safeMatches.prefix(8).map(\.displayPreviewText)
        familyProposal = texts.count >= 2 ? TemplateInferrer.propose(from: texts)?.template : nil
    }
}
