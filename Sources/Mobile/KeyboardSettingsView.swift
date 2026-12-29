// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI
import UIKit

struct KeyboardSettingsView: View {
    @Environment(MobileAppState.self) private var appState
    @Environment(\.pestoAccent) private var accent
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Pinboard.sortOrder) private var collections: [Pinboard]
    @AppStorage(Setting.keyboardCollections) private var storedCollections: String
    @AppStorage(Setting.hiddenMobileCollections) private var hiddenCollections: String
    @AppStorage(Setting.keyboardReturnsAfterInsert) private var keyboardReturns: Bool
    @AppStorage(Setting.keyboardSize) private var keyboardSize: String
    @AppStorage(Setting.keyboardCapture) private var keyboardCapture: String
    @State private var showsSetupGuide = false
    @State private var previewEntries = KeyboardPreviewSamples.entries()

    private var status: QuickInsertStatus {
        appState.quickInsertStatus
    }

    private var parsedOptions: QuickInsertSelection.Options {
        QuickInsertSelection.Options(
            storedCollections: storedCollections,
            hiddenCollectionIDs: HiddenCollections.ids(from: hiddenCollections),
            lockedCollectionIDs: LockedCollections.current(),
            returnsAfterInsert: true
        )
    }

    private var collectionsSummary: String {
        let count = parsedOptions.resolvedCollections(from: collections).count
        switch parsedOptions.collectionMode {
        case .all:
            return count == 0
                ? String(localized: "Built-in only")
                : String(localized: "All collections")
        case .custom:
            return count == 0
                ? String(localized: "Built-in only")
                : String(localized: "\(count) added")
        }
    }

    private var previewChipTitles: [String] {
        [String(localized: "All"), String(localized: "Pinned"), String(localized: "Snippets")]
            + parsedOptions.resolvedCollections(from: collections).map(\.name)
    }

    private var setupButtonTitle: LocalizedStringKey {
        (status.isAutoFillOn && status.isKeyboardAdded)
            ? "Manage Keyboard & AutoFill\u{2026}"
            : "Set Up Keyboard & AutoFill\u{2026}"
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("AutoFill") {
                    Text(status.isAutoFillOn ? "On" : "Off")
                        .foregroundStyle(status.isAutoFillOn ? Color.statusGood : .secondary)
                }
                LabeledContent("Pesto Keyboard") {
                    Text(status.isKeyboardAdded ? "Added" : "Not Added")
                        .foregroundStyle(status.isKeyboardAdded ? Color.statusGood : .secondary)
                }
                Button(setupButtonTitle) {
                    showsSetupGuide = true
                }
            } header: {
                Text("Status")
            } footer: {
                Text(
                    "AutoFill inserts clips in any text field. To add the keyboard, go to Settings \u{2192} General " +
                        "\u{2192} Keyboard \u{2192} Keyboards \u{2192} Add New Keyboard, choose Pesto, then turn on " +
                        "Allow Full Access."
                )
            }

            Section {
                NavigationLink(value: LibraryModel.SettingsDestination.keyboardCollections) {
                    LabeledContent("Collections", value: collectionsSummary)
                }
                .accessibilityIdentifier(MobileAccessibilityID.keyboardCollectionsButton)
            } header: {
                Text("Shown in Keyboard & AutoFill")
            } footer: {
                Text(
                    "All, Pinned, and Snippets (pinned clips with placeholders like {{date}}) appear " +
                        "first, followed by your collections."
                )
            }

            Section("Keyboard") {
                KeyboardSizePreview(
                    size: KeyboardSize(rawValue: keyboardSize) ?? .system, entries: previewEntries,
                    chipTitles: previewChipTitles,
                    theme: WidgetSnapshot.Theme.current(), showsKeys: true,
                    allowsHorizontalScroll: true
                )
                .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                Picker("Keyboard size", selection: $keyboardSize) {
                    Text("Small").tag(KeyboardSize.small.rawValue)
                    Text("System").tag(KeyboardSize.system.rawValue)
                    Text("Large").tag(KeyboardSize.large.rawValue)
                }
                .onChange(of: keyboardSize) { _, newValue in
                    guard let size = KeyboardSize(rawValue: newValue) else { return }
                    if KeyboardSizeStore.current?.load()?.size != size {
                        try? KeyboardSizeStore.current?.save(size)
                        appState.writeQuickInsert()
                    }
                }
                Picker("After inserting a clip", selection: $keyboardReturns) {
                    Text("Return to my keyboard").tag(true)
                    Text("Stay in Pesto").tag(false)
                }
                .onChange(of: keyboardReturns) { appState.writeQuickInsert() }
            }

            captureSection
        }
        .tint(accent)
        .sheet(isPresented: $showsSetupGuide) {
            QuickInsertSetupSheet()
        }
        .presentsInSettings(showsSetupGuide)
        .navigationTitle("Keyboard & AutoFill")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            MobileAppState.migrateQuickInsertSettingsIfNeeded()
            MobileAppState.migrateKeyboardSizeIfNeeded()
            appState.reconcileKeyboardSize()
        }
        .follows(status)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { appState.reconcileKeyboardSize() }
        }
    }

    private var savesAutomatically: Bool {
        KeyboardCaptureMode(stored: keyboardCapture) == .automatic
    }

    private var savesAutomaticallyBinding: Binding<Bool> {
        Binding(
            get: { savesAutomatically },
            set: { keyboardCapture = ($0 ? KeyboardCaptureMode.automatic : .off).rawValue }
        )
    }

    /// Copies made while the keyboard is open (ADR 0022): never a password or anything an app marks private.
    private var captureSection: some View {
        Section {
            Toggle("Save automatically", isOn: savesAutomaticallyBinding)
                .onChange(of: keyboardCapture) { appState.writeQuickInsert() }
            if savesAutomatically {
                Button("Open \(MobileOSName.current) Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
        } header: {
            Text("Copies made while the keyboard is open")
        } footer: {
            if savesAutomatically {
                Text(
                    "Saves each copy as you make it. In \(MobileOSName.current) Settings, set Pesto's Paste from " +
                        "Other Apps to Allow, or \(MobileOSName.current) asks each time. Passwords and anything " +
                        "an app marks private are never saved. Copied pictures appear in the keyboard after Pesto " +
                        "opens and checks them."
                )
            } else {
                Text(
                    "Pesto saves what you copied when you open it. To save text from the keyboard, select it " +
                        "and choose Save Selection."
                )
            }
        }
    }
}
