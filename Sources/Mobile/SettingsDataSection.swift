// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SettingsDataSection: View {
    @Environment(MobileAppState.self) private var appState
    @Environment(HistoryExport.self) private var export

    var body: some View {
        Section {
            NavigationLink(value: LibraryModel.SettingsDestination.insights) {
                Label("Insights", systemImage: "chart.bar.xaxis")
            }
            .accessibilityIdentifier(MobileAccessibilityID.insightsButton)
            NavigationLink(value: LibraryModel.SettingsDestination.backup) {
                Label("Backup", systemImage: "lock.doc")
            }
            .accessibilityIdentifier(MobileAccessibilityID.backupSettingsButton)
            FileImportButton(title: "Import Collection (.pesto)\u{2026}", types: CollectionFileType.importableTypes) {
                _ = appState.openCollectionFile($0)
            }
            .accessibilityIdentifier(MobileAccessibilityID.importCollectionButton)
            Button("Export History (JSON)\u{2026}") { export.start { await appState.exportHistoryJSON() } }
                .disabled(export.isRunning)
                .accessibilityIdentifier(MobileAccessibilityID.exportHistoryButton)
            FileImportButton(title: "Import History (JSON)\u{2026}", types: [.json]) { url in
                Task { await appState.importHistoryJSON(from: url) }
            }
            .accessibilityIdentifier(MobileAccessibilityID.importHistoryButton)
        } header: {
            SettingsSectionHeader(title: "Data", symbol: "externaldrive")
        } footer: {
            Text(
                "Backups are encrypted files you can restore on any iPhone, iPad or Mac. " +
                    "Collections share as .pesto files with their clips. History exports save text clips as JSON."
            )
        }
    }
}

struct SettingsClearSection: View {
    @Environment(MobileAppState.self) private var appState
    @Query(filter: #Predicate<Pinboard> { !$0.isSmart }) private var manualCollections: [Pinboard]
    @State private var clearCount = 0
    @State private var isConfirming = false

    var body: some View {
        Section {
            Button("Clear History", role: .destructive) { Task { await ask() } }
                .presentsInSettings(isConfirming)
                .confirmationDialog(
                    String(localized: "Clear \(clearCount) clips?"), isPresented: $isConfirming,
                    titleVisibility: .visible
                ) {
                    Button("Clear", role: .destructive) { Task { await appState.clearHistory() } }
                } message: {
                    Text(
                        manualCollections.isEmpty
                            ? "This deletes every clip that is not pinned. It can\u{2019}t be undone."
                            :
                            "This deletes every clip that is not pinned or in a collection. It can\u{2019}t be undone."
                    )
                    if appState.sync?.isEnabled == true { Text(verbatim: SyncCopy.clearReachesDevices) }
                }
        } footer: {
            Text(
                manualCollections.isEmpty
                    ? "Pinned clips are kept."
                    : "Pinned clips and clips in collections are kept."
            )
        }
    }

    private func ask() async {
        clearCount = await appState.nonPinnedCount()
        if clearCount > 0 {
            isConfirming = true
        } else {
            appState.tell(String(localized: "There is nothing to clear."))
        }
    }
}
