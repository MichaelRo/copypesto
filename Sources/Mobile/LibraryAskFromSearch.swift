// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Return in the search field asks Pesto when the words read as a question, and Command-Return always does.
struct LibraryAskFromSearch: ViewModifier {
    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library

    func body(content: Content) -> some View {
        content
            .autocorrectionDisabled(false)
            .onSubmit(of: .search) {
                if AskHeuristic.returnAsks(text: library.query, resultCount: library.visibleResultCount) { ask() }
            }
            .onKeyPress(.return, phases: .down) { press in
                guard press.modifiers.contains(.command),
                      library.isSearching,
                      !library.query.trimmingCharacters(in: .whitespaces).isEmpty else { return .ignored }
                ask()
                return .handled
            }
            .onChange(of: library.query) { _, newValue in
                if library.isAsking, newValue != library.activeAskSentence { library.cancelAsk() }
            }
    }

    private func ask() {
        library.startAsk(
            using: { await appState.askPesto($0) },
            isLocked: { appState.isHistoryLockedNow() }
        )
    }
}
