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
    @Environment(\.horizontalSizeClass) private var sheetSizeClass
    @ScaledMetric private var sidebarWidth: CGFloat = 260
    @ScaledMetric(relativeTo: .body) private var sidebarIconWidth: CGFloat = 24
    @State private var isRootVisible = true
    @State private var export = HistoryExport()
    @State private var collapsedColumn = NavigationSplitViewColumn.sidebar

    var body: some View {
        Group {
            if usesSidebar { sidebarLayout } else { listLayout }
        }
        .presentationSizing(.page)
        .overlay(alignment: .bottom) { LibraryBanners(messagesOnly: true) }
        #if DEBUG
            .overlay(alignment: .bottomLeading) {
                UITestLayout.swapControl(
                    library: library, actual: usesSidebar ? .regular : .compact,
                    identifier: UITestLayout.settingsSwapIdentifier
                )
            }
        #endif
            .collectionImportConfirmation(active: canConfirmCollectionImport)
                .sheet(item: $export.share, onDismiss: export.finish) { share in
                    ShareSheet(items: share.items, files: share.files).presentationDetents([.medium, .large])
                }
                .onDisappear(perform: export.cancel)
                .environment(export)
                .follows(appState.quickInsertStatus)
                .modifier(MobileAccent())
                .onAppear {
                    MobileAppState.migrateQuickInsertSettingsIfNeeded()
                    MobileAppState.migrateKeyboardSizeIfNeeded()
                }
                .onChange(of: library.settingsPlace, initial: true) { _, place in
                    if place != SettingsPlace() { collapsedColumn = .detail }
                }
    }

    private var listLayout: some View {
        @Bindable var library = library
        return NavigationStack(path: $library.settingsPlace.listPath) {
            SettingsView(close: close)
                .settingsGround()
                .onAppear { isRootVisible = true }
                .onDisappear { isRootVisible = false }
                .modifier(SettingsRootSwipeCloseModifier(
                    enabled: allowsSwipeClose, isAtRoot: isRootVisible && library.settingsPlace.listPath.isEmpty,
                    onClose: onClose
                ))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { doneButton }
                .navigationDestination(for: LibraryModel.SettingsDestination.self, destination: destinationView)
        }
    }

    private var sidebarLayout: some View {
        @Bindable var library = library
        return NavigationSplitView(columnVisibility: .constant(.all), preferredCompactColumn: $collapsedColumn) {
            List(SettingsPage.allCases, selection: pageSelection) { page in
                HStack(spacing: 10) {
                    Image(systemName: page.symbol)
                        .frame(width: min(sidebarIconWidth, 34))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text(page.title)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier(MobileAccessibilityID.settingsPage(page.rawValue))
            }
            .settingsGround()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .navigationSplitViewColumnWidth(min: 240, ideal: sidebarWidth, max: 420)
            .toolbar(removing: .sidebarToggle)
            .toolbar {
                // A sheet too narrow for two columns shows this list alone.
                if sheetSizeClass == .compact { doneButton }
            }
        } detail: {
            NavigationStack(path: $library.settingsPlace.path) {
                SettingsPageView(page: library.settingsPlace.page, close: close)
                    .settingsGround()
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { doneButton }
                    .navigationDestination(for: LibraryModel.SettingsDestination.self, destination: destinationView)
            }
        }
        .navigationSplitViewStyle(.balanced)
    }

    private var pageSelection: Binding<SettingsPage?> {
        Binding(get: { library.settingsPlace.page }, set: { chosen in
            if let chosen { library.settingsPlace.choose(chosen) }
            collapsedColumn = .detail
        })
    }

    private var doneButton: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
    }

    private func close() {
        onClose?() ?? dismiss()
    }

    private var canConfirmCollectionImport: Bool {
        export.share == nil && library.settingsPresentations
            .isEmpty && (appState.sync?.flow ?? .idle) == .idle && appState.sync?.pendingJoin == nil
    }

    private func destinationView(_ destination: LibraryModel.SettingsDestination) -> some View {
        Group {
            switch destination {
            case .keyboard: KeyboardSettingsView()
            case .keyboardCollections: KeyboardCollectionsView()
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
