// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI

struct LibraryEmptyState: View {
    let isEmpty: Bool
    let hasClips: Bool
    let scope: LibraryScope
    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(\.pestoAccent) private var accent
    @Environment(\.pestoAccentLabel) private var accentLabel
    @Query(sort: \Pinboard.sortOrder) private var collections: [Pinboard]

    var body: some View {
        if isEmpty {
            let trimmed = library.query.trimmingCharacters(in: .whitespaces)
            if !hasClips {
                ContentUnavailableView {
                    Label("No Clips Yet", systemImage: "doc.on.clipboard")
                } description: {
                    Text("Paste what you copied to keep it here, or write a new note.")
                } actions: {
                    PasteButton(supportedContentTypes: ItemProviderCapture.acceptedTypes) { providers in
                        let destination = appState.resolvedDefaultPasteCollectionID()
                        Task {
                            await appState.pasteFromToolbar(
                                providers, into: destination, assignCollectionOnlyIfUnfiled: true
                            )
                        }
                    }
                    .tint(accent)
                    .foregroundStyle(accentLabel)
                    Button("New Note", systemImage: "square.and.pencil") {
                        library.noteSavesToAll = false
                        library.isComposing = true
                    }
                    .buttonStyle(.bordered)
                }
            } else if library.isAsking {
                ContentUnavailableView {
                    ProgressView()
                } description: {
                    Text("Asking Pesto\u{2026}")
                }
            } else if !trimmed.isEmpty || (library.isSearching && library.filter.hasAnySearchFilter) {
                let advice = searchAdvice(query: trimmed)
                let canAsk = library.canOfferAsk
                let looksLikeQuestion = canAsk && AskHeuristic.looksLikeQuestion(trimmed)
                ContentUnavailableView {
                    Label("Nothing Matches", systemImage: "magnifyingglass")
                } description: {
                    Text(
                        looksLikeQuestion
                            ? String(
                                localized:
                                "Choose Ask Pesto or press the search key on the keyboard to turn this into filters."
                            )
                            : advice.sentence
                    )
                } actions: {
                    if looksLikeQuestion {
                        askEmptyStateButton(prominent: true)
                        adviceEmptyStateButton(advice, prominent: false)
                    } else {
                        adviceEmptyStateButton(advice, prominent: true)
                        if canAsk {
                            askEmptyStateButton(prominent: false)
                        }
                    }
                }
            } else if isSnippetsScope {
                ContentUnavailableView {
                    Label("No Snippets Yet", systemImage: "curlybraces")
                } description: {
                    Text(
                        "Use placeholders like {{date}} or fill-in questions, or save any clip as a snippet " +
                            "from its menu."
                    )
                } actions: {
                    Button("New Snippet\u{2026}", systemImage: "curlybraces") {
                        library.beginNewSnippet()
                    }
                    .buttonStyle(.pestoProminent)
                    .accessibilityIdentifier(MobileAccessibilityID.newSnippetButton)
                }
            } else {
                ContentUnavailableView("Nothing Here", systemImage: "tray", description: Text(scopeText))
            }
        }
    }

    private func searchAdvice(query: String) -> NoResultsAdvice {
        let appNames: [String] = if let bundleID = library.filter.sourceBundleID,
                                    let name = library.appName(for: bundleID, in: appState.historyStore)
        {
            [name]
        } else {
            []
        }
        return NoResultsAdvice.make(
            query: query,
            kinds: library.filter.kinds,
            date: library.filter.effectiveDateFilter,
            appNames: appNames,
            sensitiveOnly: library.filter.sensitiveOnly,
            remoteOnly: library.filter.otherDevicesOnly,
            showsHidden: false,
            scopeName: searchedScopeName
        )
    }

    private func apply(_ action: NoResultsAdvice.Action) {
        switch action {
        case .clearFilters: library.filter.clearSearchFilters()
        case .clearSearch: library.query = ""
        case .searchAllClips: library.filter.scope = .all
        }
    }

    @ViewBuilder
    private func askEmptyStateButton(prominent: Bool) -> some View {
        let button = Button("Ask Pesto", systemImage: "sparkles") {
            library.startAsk(
                using: { await appState.askPesto($0) },
                isLocked: { appState.isHistoryLockedNow() }
            )
        }
        .accessibilityIdentifier(MobileAccessibilityID.emptyStateAskButton)
        if prominent {
            button.buttonStyle(.pestoProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    private func adviceEmptyStateButton(_ advice: NoResultsAdvice, prominent: Bool) -> some View {
        let button = Button(advice.buttonTitle) {
            withAnimation(Motion.animation(.pestoQuick)) {
                apply(advice.action)
            }
        }
        .accessibilityIdentifier(MobileAccessibilityID.noResultsAdviceButton)
        if prominent {
            button.buttonStyle(.pestoProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    private var isSnippetsScope: Bool {
        guard case let .collection(id) = scope else { return false }
        if id == PredicateRuleSet.snippetsCollectionID { return true }
        return collections.first(where: { $0.id == id })?.isSnippetsSmartCollection == true
    }

    private var searchedScopeName: String? {
        switch scope {
        case .all: nil
        case .pinned: String(localized: "Pinned")
        case let .collection(id): collections.first { $0.id == id }?.name
        }
    }

    private var scopeText: String {
        if library.isSearching, !library.filter.kinds.isEmpty {
            return String(localized: "No clip of this kind matches.")
        }
        return switch scope {
        case .pinned: String(localized: "Pin a clip to keep it here for good.")
        case .collection: String(localized: "Add a clip to this collection from its menu.")
        case .all: String(localized: "Nothing matches.")
        }
    }
}
