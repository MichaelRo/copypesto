// SPDX-License-Identifier: MIT
import AuthenticationServices
import LocalAuthentication
import PestoCore
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The few settings the iOS app has. What only a Mac does (shortcuts, the login item, app exclusions) is not here.
struct SettingsView: View {
    var onClose: (() -> Void)?
    @Environment(MobileAppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pestoAccent) private var accent
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Pinboard.sortOrder) private var collections: [Pinboard]
    @AppStorage(Setting.appTheme) private var theme: String
    @AppStorage(Setting.appThemeDark) private var darkTheme: String
    @AppStorage(Setting.accentColorHex) private var accentColorHex: String
    @AppStorage(Setting.appearanceMode) private var appearance: String
    @AppStorage(Setting.authenticationGraceMinutes) private var graceMinutes: Int
    @AppStorage(Setting.addsCopiesOnOpen) private var addsCopiesOnOpen: Bool
    @AppStorage(Setting.defaultPasteCollectionID) private var defaultPasteCollectionID: String
    @AppStorage(Setting.showsClipsOutsideWhileLocked) private var showsClipsOutsideWhileLocked: Bool
    @AppStorage(Setting.widgetsEnabled) private var widgetsEnabled: Bool
    @AppStorage(Setting.skipSensitiveMedia) private var skipSensitiveMedia: Bool
    @AppStorage(Setting.nsfwMode) private var nsfwModeRaw: String
    @AppStorage(Setting.biometricLockEnabled) private var lockEnabled: Bool
    @AppStorage(Setting.linkPreviews) private var linkPreviews: Bool
    @AppStorage(Setting.retentionDays) private var retentionDays: Int
    @AppStorage(Setting.retentionMaxItems) private var retentionMaxItems: Int
    @AppStorage(Setting.hiddenMobileCollections) private var hiddenCollectionsStored: String
    @State private var pendingRetention: PendingRetention?
    @AppStorage(Setting.screenSharingPrivacy) private var coversWhileCaptured: Bool
    @State private var biometry = DeviceAuthenticationWords.biometry()
    @State private var clearCount = 0
    @State private var isConfirmingClear = false
    @State private var isAutoFillEnabled = false
    @State private var isKeyboardAdded = false
    @State private var exportedShare: ClipShare?
    @State private var historyExportTask: Task<Void, Never>?
    @State private var activeImport: ImportKind?

    private enum ImportKind {
        case collection
        case history
    }

    private struct PendingRetention: Identifiable {
        let id = UUID()
        let days: Int
        let maxItems: Int
        let count: Int
    }

    var body: some View {
        Form {
            appearanceSection
            Section {
                Toggle("Add copies when Pesto opens", isOn: $addsCopiesOnOpen)
                    .accessibilityIdentifier(MobileAccessibilityID.addsCopiesToggle)
                    .onChange(of: addsCopiesOnOpen) { _, on in
                        if on { Task { await appState.clipboardDidBecomeActive() } }
                    }
                if addsCopiesOnOpen {
                    AutomaticCaptureStatusRow(status: appState.automaticCaptureStatus)
                    Button("Open iOS Paste Settings", systemImage: "arrow.up.right") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            appState.openExternally(url)
                        }
                    }
                }
                if !manualCollections.isEmpty {
                    Picker("Save pasted clips to", selection: defaultPasteBinding) {
                        Text("All Clips").tag("")
                        ForEach(manualCollections) { board in
                            Text(board.name).tag(board.id.uuidString)
                        }
                    }
                    .tint(accent)
                    .id(resolvedAccentHex)
                }
                Picker("Keep clips for", selection: retentionDaysChoice) {
                    ForEach(RetentionChoices.ageDays, id: \.self) { Text(RetentionChoices.ageLabel($0)).tag($0) }
                    if !RetentionChoices.isPresetAge(retentionDays) {
                        Text(String(localized: "Custom (\(retentionDays) days)")).tag(retentionDays)
                    }
                }
                .tint(accent)
                .id(resolvedAccentHex)
                .accessibilityIdentifier(MobileAccessibilityID.retentionAgePicker)
                Picker("Keep at most", selection: retentionMaxItemsChoice) {
                    ForEach(RetentionChoices.itemCounts, id: \.self) { Text("\($0.formatted()) clips").tag($0) }
                    if !RetentionChoices.isPresetCount(retentionMaxItems) {
                        Text(String(localized: "Custom (\(retentionMaxItems) clips)")).tag(retentionMaxItems)
                    }
                }
                .tint(accent)
                .id(resolvedAccentHex)
            } header: {
                SettingsSectionHeader(title: "History & Capture", symbol: "clock.arrow.circlepath")
            } footer: {
                if manualCollections.isEmpty {
                    Text(
                        "Pinned clips are always kept. To skip the iOS paste prompt when Pesto opens, set Paste from " +
                            "Other Apps to Allow in iOS Settings."
                    )
                } else {
                    Text(
                        "Pinned clips and clips in a collection are never removed by retention or Clear History. " +
                            "To skip the iOS paste prompt when Pesto opens, set Paste from Other Apps to Allow in " +
                            "iOS Settings."
                    )
                }
            }
            Section {
                PrivacyPromiseRow()
                Toggle(DeviceAuthenticationWords.lockToggleTitle(for: biometry), isOn: lockBinding)
                    .disabled(!lockEnabled && !appState.historyLock.canAuthenticate)
                    .accessibilityIdentifier(MobileAccessibilityID.historyLockToggle)
                if lockEnabled {
                    Toggle("Allow in Widgets and Keyboard while locked", isOn: $showsClipsOutsideWhileLocked)
                        .accessibilityIdentifier(MobileAccessibilityID.showsClipsOutsideToggle)
                        .onChange(of: showsClipsOutsideWhileLocked) { appState.showsClipsOutsideSettingChanged() }
                    Picker(DeviceAuthenticationWords.graceTitle(for: biometry), selection: $graceMinutes) {
                        ForEach(AuthenticationGrace.choices, id: \.self) { minutes in
                            Text(Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes])))
                                .tag(minutes)
                        }
                    }
                    .tint(accent)
                    .id(resolvedAccentHex)
                }
                Toggle("Load link previews", isOn: $linkPreviews)
                    .accessibilityIdentifier(MobileAccessibilityID.linkPreviewsToggle)
                Picker("Explicit pictures and links", selection: explicitContentChoice) {
                    ForEach(NSFWMode.Selection.allCases, id: \.self) { choice in
                        Text(Self.contentFilterLabel(for: choice)).tag(choice)
                    }
                }
                .tint(accent)
                .id(resolvedAccentHex)
                .onChange(of: explicitContentChoice.wrappedValue) { _, choice in
                    Task {
                        if choice != .show, let service = appState.storageService {
                            _ = try? await service.rescanNSFWImages()
                        }
                        appState.writeQuickInsert()
                        await appState.writeWidget()
                    }
                }
                if skipSensitiveMedia {
                    Text(
                        "Strict skips flagged links and unverifiable pictures. Link checks stay on this device."
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    if !OnDeviceImageScreener.isAvailable {
                        Text("On-device screening is unavailable. Pesto skips new pictures and GIFs.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle("Hide clips while the screen is recorded or shared", isOn: $coversWhileCaptured)
                    .accessibilityIdentifier(MobileAccessibilityID.captureCoverToggle)
                    .onChange(of: coversWhileCaptured) { _, on in appState.secretReveal.coversWhileCaptured = on }
                Toggle("Hide clip contents now", isOn: hiddenByHand)
                    .accessibilityIdentifier(MobileAccessibilityID.hideContentsToggle)
                NavigationLink("Learned from Your Choices", value: LibraryModel.SettingsDestination.learnedRules)
                    .accessibilityIdentifier(MobileAccessibilityID.learnedRulesButton)
            } header: {
                SettingsSectionHeader(title: "Privacy", symbol: "lock.shield")
            } footer: {
                Text(
                    "Masked secrets and screen-capture covers stay hidden until shown. Only link previews ever " +
                        "contact a link\u{2019}s site."
                )
            }
            OtherDevicesSection()
            AppleIntelligenceSection()
            extensionsSection
            hiddenCollectionsSection
            dataSection
            Section {
                FeedbackLinks()
                Link(destination: CompanionApps.macDownload) {
                    Label("Pesto for Mac", systemImage: "laptopcomputer")
                }
                .accessibilityIdentifier(MobileAccessibilityID.supportMacDownloadLink)
            } header: {
                SettingsSectionHeader(title: "Support", symbol: "questionmark.circle")
            }
            Section {
                Button("Clear History", role: .destructive) { Task { await askToClear() } }
            } footer: {
                Text(
                    manualCollections.isEmpty
                        ? "Pinned clips are kept."
                        : "Pinned clips and clips in collections are kept."
                )
            }
            Section {
                NavigationLink("Review Your Setup\u{2026}", value: LibraryModel.SettingsDestination.setupReview)
                    .accessibilityIdentifier(MobileAccessibilityID.setupReviewButton)
                Button("Show Welcome Again") {
                    appState.requestWelcomeAgain()
                    if let onClose {
                        onClose()
                    } else {
                        dismiss()
                    }
                }
                .accessibilityIdentifier(MobileAccessibilityID.showWelcomeAgain)
            } footer: {
                Text(AppVersion.displayString())
            }
        }
        .tint(accent)
        .navigationTitle("Settings")
        .onAppear {
            MobileAppState.migrateQuickInsertSettingsIfNeeded()
            MobileAppState.migrateKeyboardSizeIfNeeded()
            Task { await refreshQuickInsertStatus() }
        }
        .task { await refreshQuickInsertStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await refreshQuickInsertStatus() }
            }
        }
        .confirmationDialog(
            String(localized: "Clear \(clearCount) clips?"), isPresented: $isConfirmingClear, titleVisibility: .visible
        ) {
            Button("Clear", role: .destructive) { Task { await appState.clearHistory() } }
        } message: {
            Text(
                manualCollections.isEmpty
                    ? "This deletes every clip that is not pinned. It can\u{2019}t be undone."
                    : "This deletes every clip that is not pinned or in a collection. It can\u{2019}t be undone."
            )
            if appState.sync?.isEnabled == true { Text(verbatim: SyncCopy.clearReachesDevices) }
        }
        .confirmationDialog(
            String(localized: "Delete \(pendingRetention?.count ?? 0) clips?"), isPresented: isConfirmingRetention,
            titleVisibility: .visible, presenting: pendingRetention
        ) { change in
            Button("Delete", role: .destructive) { apply(change) }
        } message: { _ in
            Text(
                manualCollections.isEmpty
                    ? "Clips past the new limit are deleted now. Pinned clips stay. It can\u{2019}t be undone."
                    : "Clips past the new limit are deleted now. Pinned clips and clips in collections stay. " +
                    "It can\u{2019}t be undone."
            )
        }
        .sheet(item: $exportedShare) { share in
            ShareSheet(items: share.items, files: share.files).presentationDetents([.medium, .large])
        }
        .onDisappear {
            historyExportTask?.cancel()
            exportedShare?.files.forEach(ShareFile.remove)
        }
        .fileImporter(
            isPresented: isImportingFile,
            allowedContentTypes: activeImport == .history ? [.json] : CollectionFileType.importableTypes
        ) { result in
            let kind = activeImport
            activeImport = nil
            guard case let .success(url) = result else { return }
            switch kind {
            case .collection:
                _ = appState.openCollectionFile(url)
            case .history:
                Task { await appState.importHistoryJSON(from: url) }
            case nil:
                break
            }
        }
        .collectionImportConfirmation(active: canConfirmCollectionImport)
    }

    private var isImportingFile: Binding<Bool> {
        Binding(get: { activeImport != nil }, set: { if !$0 { activeImport = nil } })
    }

    private var canConfirmCollectionImport: Bool {
        exportedShare == nil && !isConfirmingClear && pendingRetention == nil && activeImport == nil
            && (appState.sync?.flow ?? .idle) == .idle && appState.sync?.pendingJoin == nil
    }

    private var manualCollections: [Pinboard] {
        collections.filter { !$0.isSmart }
    }

    private var defaultPasteBinding: Binding<String> {
        Binding(
            get: {
                guard let id = UUID(uuidString: defaultPasteCollectionID),
                      manualCollections.contains(where: { $0.id == id }) else { return "" }
                return id.uuidString
            },
            set: { defaultPasteCollectionID = $0 }
        )
    }

    private var retentionDaysChoice: Binding<Int> {
        Binding(get: { retentionDays }, set: { askToChangeRetention(days: $0, maxItems: retentionMaxItems) })
    }

    private var retentionMaxItemsChoice: Binding<Int> {
        Binding(get: { retentionMaxItems }, set: { askToChangeRetention(days: retentionDays, maxItems: $0) })
    }

    private var isConfirmingRetention: Binding<Bool> {
        Binding(get: { pendingRetention != nil }, set: { if !$0 { pendingRetention = nil } })
    }

    private func askToChangeRetention(days: Int, maxItems: Int) {
        Task {
            let count = await appState.clipsLeaving(days: days, maxItems: maxItems)
            let change = PendingRetention(days: days, maxItems: maxItems, count: count)
            if count > 0 { pendingRetention = change } else { apply(change) }
        }
    }

    private func apply(_ change: PendingRetention) {
        retentionDays = change.days
        retentionMaxItems = change.maxItems
        pendingRetention = nil
        Task { await appState.pruneHistory() }
    }

    private func askToClear() async {
        clearCount = await appState.nonPinnedCount()
        if clearCount > 0 {
            isConfirmingClear = true
        } else {
            appState.tell(String(localized: "There is nothing to clear."))
        }
    }

    private static func contentFilterLabel(for selection: NSFWMode.Selection) -> LocalizedStringKey {
        switch selection {
        case .show: "Show"
        case .blur: "Blur"
        case .hide: "Hide"
        case .strict: "Strict"
        }
    }

    private var explicitContentChoice: Binding<NSFWMode.Selection> {
        Binding(
            get: { NSFWMode.Selection(displayModeRaw: nsfwModeRaw, strict: skipSensitiveMedia) },
            set: { choice in
                if let mode = choice.storedDisplayMode { nsfwModeRaw = mode.rawValue }
                skipSensitiveMedia = choice == .strict
            }
        )
    }

    /// Turning the lock on needs a device that can authenticate; turning it off asks again, always (ADR 0003).
    private var lockBinding: Binding<Bool> {
        Binding(get: { lockEnabled }, set: { wantsOn in
            if wantsOn {
                guard HistoryLockPolicy.canSwitchOn(using: appState.historyLock.authenticator) else { return }
                lockEnabled = true
                appState.historyLockSettingChanged()
                return
            }
            Task {
                guard await HistoryLockPolicy.permitsTurningLockOff(
                    using: appState.historyLock.authenticator, reason: String(localized: "Turn off the history lock"),
                    grace: appState.historyLock.grace
                ) else { return }
                lockEnabled = false
                appState.historyLockSettingChanged()
            }
        })
    }

    private var resolvedAccentHex: String {
        MobileTheme.resolve(
            accent: accentColorHex, theme: theme, darkTheme: darkTheme, isDark: colorScheme == .dark
        ).accentHex
    }

    private var activeThemeBinding: Binding<String> {
        Binding(
            get: { AppTheme.resolve(light: theme, dark: darkTheme, isDark: colorScheme == .dark).rawValue },
            set: { newValue in
                if colorScheme == .dark {
                    darkTheme = newValue
                } else {
                    theme = newValue
                }
            }
        )
    }

    private var hiddenByHand: Binding<Bool> {
        Binding(
            get: { appState.secretReveal.isHiddenByHand },
            set: { appState.secretReveal.isHiddenByHand = $0 }
        )
    }

    private func refreshQuickInsertStatus() async {
        let state = await ASCredentialIdentityStore.shared.state()
        isAutoFillEnabled = state.isEnabled
        isKeyboardAdded = PestoKeyboardPresence.isAdded
    }
}

private extension SettingsView {
    @ViewBuilder
    var hiddenCollectionsSection: some View {
        let hiddenIDs = HiddenCollections.ids(from: hiddenCollectionsStored)
        let hiddenBoards = collections.filter { hiddenIDs.contains($0.id) }
        if !hiddenBoards.isEmpty {
            Section("Hidden Collections") {
                ForEach(hiddenBoards) { board in
                    Button {
                        hiddenCollectionsStored = HiddenCollections.toggle(board.id, in: hiddenCollectionsStored)
                        appState.writeQuickInsert()
                    } label: {
                        LabeledContent(board.name, value: String(localized: "Show"))
                    }
                }
                Button("Show All Collections") {
                    hiddenCollectionsStored = ""
                    appState.writeQuickInsert()
                }
            }
        }
    }

    var dataSection: some View {
        Section {
            NavigationLink(value: LibraryModel.SettingsDestination.insights) {
                Label("Insights", systemImage: "chart.bar.xaxis")
            }
            .accessibilityIdentifier(MobileAccessibilityID.insightsButton)
            NavigationLink(value: LibraryModel.SettingsDestination.backup) {
                Label("Backup", systemImage: "lock.doc")
            }
            .accessibilityIdentifier(MobileAccessibilityID.backupSettingsButton)
            Button("Import Collection (.pesto)\u{2026}") {
                activeImport = .collection
            }
            .accessibilityIdentifier(MobileAccessibilityID.importCollectionButton)
            Button("Export History (JSON)\u{2026}") {
                guard historyExportTask == nil else { return }
                historyExportTask = Task {
                    defer { historyExportTask = nil }
                    guard let url = await appState.exportHistoryJSON() else { return }
                    guard !Task.isCancelled else {
                        ShareFile.remove(url)
                        return
                    }
                    exportedShare = ClipShare(file: url, title: "pesto-history.json")
                }
            }
            .disabled(historyExportTask != nil)
            .accessibilityIdentifier(MobileAccessibilityID.exportHistoryButton)
            Button("Import History (JSON)\u{2026}") {
                activeImport = .history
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

struct SettingsSheet: View {
    var onClose: (() -> Void)?
    var allowsSwipeClose = false
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.pestoSurface) private var ground
    @State private var path: [LibraryModel.SettingsDestination] = []
    @State private var isRootVisible = true

    var body: some View {
        NavigationStack(path: $path) {
            SettingsView(onClose: onClose)
                .scrollContentBackground(.hidden)
                .background(ground.ignoresSafeArea())
                .onAppear { isRootVisible = true }
                .onDisappear { isRootVisible = false }
                .modifier(SettingsRootSwipeCloseModifier(
                    enabled: allowsSwipeClose, isAtRoot: isRootVisible && path.isEmpty, onClose: onClose
                ))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { onClose?() ?? dismiss() }
                    }
                }
                .navigationDestination(for: LibraryModel.SettingsDestination.self) { destination in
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
        }
        .overlay(alignment: .bottom) { LibraryBanners(messagesOnly: true) }
        .modifier(MobileAccent())
        .onAppear {
            if let destination = library.settingsDestination { path = [destination] }
        }
        .onChange(of: library.settingsDestination) { _, destination in
            path = destination.map { [$0] } ?? []
        }
    }
}

extension SettingsView {
    var appearanceSection: some View {
        Section {
            MobileThemeCards(selection: activeThemeBinding)
                .onChange(of: theme) {
                    appState.writeQuickInsert()
                    Task { await appState.writeWidget() }
                }
                .onChange(of: darkTheme) {
                    appState.writeQuickInsert()
                    Task { await appState.writeWidget() }
                }
            MobileAppearancePicker(
                selection: $appearance, lightTheme: AppTheme(stored: theme), darkTheme: AppTheme(stored: darkTheme)
            )
            MobileAccentPicker(selection: $accentColorHex, theme: theme, darkTheme: darkTheme)
                .onChange(of: accentColorHex) {
                    appState.writeQuickInsert()
                    Task { await appState.writeWidget() }
                }
            MobileAppIconToggle()
        } header: {
            SettingsSectionHeader(title: "Appearance", symbol: "paintpalette")
        } footer: {
            Text("When Match App Icon is on, iOS asks you to confirm each Home Screen icon change.")
        }
    }

    var extensionsSection: some View {
        Section {
            NavigationLink {
                KeyboardSettingsView()
            } label: {
                LabeledContent(
                    "Keyboard & AutoFill",
                    value: (isAutoFillEnabled || isKeyboardAdded)
                        ? String(localized: "On")
                        : String(localized: "Set Up")
                )
            }
            NavigationLink(value: LibraryModel.SettingsDestination.snippets) {
                Label("Snippets", systemImage: "curlybraces")
            }
            Toggle("Clips in widgets", isOn: $widgetsEnabled)
                .accessibilityIdentifier(MobileAccessibilityID.widgetsToggle)
                .onChange(of: widgetsEnabled) { _, on in
                    Task {
                        if on {
                            await appState.refreshWidgetPresence()
                        } else {
                            appState.removeWidget()
                        }
                    }
                }
            if widgetsEnabled {
                Text("iOS controls whether widgets can show clips while your device is locked.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } header: {
            SettingsSectionHeader(title: "Extensions", symbol: "puzzlepiece.extension")
        } footer: {
            Text("Secrets and explicit clips never appear in widgets. Edit a widget to choose what it shows.")
        }
    }
}
