// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct SettingsSheet: View {
    var onClose: (() -> Void)?
    var allowsSwipeClose = false
    /// The iPad's layout. The presenter decides: inside a sheet the size class describes the sheet.
    var usesSidebar = false
    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var path: [LibraryModel.SettingsDestination] = []
    @State private var page: SettingsPage? = .appearance
    @State private var isRootVisible = true

    var body: some View {
        Group {
            if usesSidebar { sidebarLayout } else { listLayout }
        }
        .presentationSizing(.page)
        .overlay(alignment: .bottom) { LibraryBanners(messagesOnly: true) }
        .collectionImportConfirmation(active: canConfirmCollectionImport)
        .follows(appState.quickInsertStatus)
        .modifier(MobileAccent())
        .onAppear {
            MobileAppState.migrateQuickInsertSettingsIfNeeded()
            MobileAppState.migrateKeyboardSizeIfNeeded()
            if let destination = library.settingsDestination { open(destination) }
        }
        .onChange(of: library.settingsDestination) { _, destination in
            if let destination { open(destination) } else { path = [] }
        }
    }

    private var listLayout: some View {
        NavigationStack(path: $path) {
            SettingsView(close: close)
                .settingsGround()
                .onAppear { isRootVisible = true }
                .onDisappear { isRootVisible = false }
                .modifier(SettingsRootSwipeCloseModifier(
                    enabled: allowsSwipeClose, isAtRoot: isRootVisible && path.isEmpty, onClose: onClose
                ))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { doneButton }
                .navigationDestination(for: LibraryModel.SettingsDestination.self, destination: destinationView)
        }
    }

    private var sidebarLayout: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(SettingsPage.allCases, selection: pageSelection) { page in
                Label(page.title, systemImage: page.symbol)
                    .accessibilityIdentifier(MobileAccessibilityID.settingsPage(page.rawValue))
            }
            .settingsGround()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .navigationSplitViewColumnWidth(260)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            NavigationStack(path: $path) {
                SettingsPageView(page: page ?? .appearance, close: close)
                    .settingsGround()
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { doneButton }
                    .navigationDestination(for: LibraryModel.SettingsDestination.self, destination: destinationView)
            }
        }
        .navigationSplitViewStyle(.balanced)
    }

    /// A row of the sidebar starts at its own first page, not where the last one was left.
    private var pageSelection: Binding<SettingsPage?> {
        Binding(get: { page }, set: { chosen in
            path = []
            page = chosen
        })
    }

    private var doneButton: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
    }

    private func close() {
        onClose?() ?? dismiss()
    }

    private func open(_ destination: LibraryModel.SettingsDestination) {
        guard usesSidebar else { return path = [destination] }
        let place = SettingsPage.place(of: destination)
        page = place.page
        path = place.path
    }

    private var canConfirmCollectionImport: Bool {
        (appState.sync?.flow ?? .idle) == .idle && appState.sync?.pendingJoin == nil
    }

    private func destinationView(_ destination: LibraryModel.SettingsDestination) -> some View {
        Group {
            switch destination {
            case .keyboard: KeyboardSettingsView()
            case .sync: SyncSettingsView()
            case .snippets: SnippetsSettingsView()
            case .insights: MobileInsightsView()
            case .backup: BackupSettingsView()
            case .learnedRules: LearnedRulesSettingsView()
            case .setupReview: MobileSetupReviewView()
            }
        }
        .settingsGround()
        .toolbar {
            // The sidebar stays beside a deeper page, so the way out does too.
            if usesSidebar { doneButton }
        }
    }
}
