// SPDX-License-Identifier: MIT
import LocalAuthentication
import PestoCore
import SwiftUI

struct SettingsPrivacySection: View {
    @Environment(MobileAppState.self) private var appState
    @Environment(\.pestoAccent) private var accent
    @AppStorage(Setting.authenticationGraceMinutes) private var graceMinutes: Int
    @AppStorage(Setting.showsClipsOutsideWhileLocked) private var showsClipsOutsideWhileLocked: Bool
    @AppStorage(Setting.skipSensitiveMedia) private var skipSensitiveMedia: Bool
    @AppStorage(Setting.nsfwMode) private var nsfwModeRaw: String
    @AppStorage(Setting.biometricLockEnabled) private var lockEnabled: Bool
    @AppStorage(Setting.linkPreviews) private var linkPreviews: Bool
    @AppStorage(Setting.screenSharingPrivacy) private var coversWhileCaptured: Bool
    @AppStorage(Setting.stripMetadataOnDragOut) private var stripMetadataOnDragOut: Bool
    @State private var biometry = DeviceAuthenticationWords.biometry()

    var body: some View {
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
                .id(accent)
            }
            Toggle("Load link previews", isOn: $linkPreviews)
                .accessibilityIdentifier(MobileAccessibilityID.linkPreviewsToggle)
            Picker("Explicit pictures and links", selection: explicitContentChoice) {
                ForEach(NSFWMode.Selection.allCases, id: \.self) { choice in
                    Text(Self.contentFilterLabel(for: choice)).tag(choice)
                }
            }
            .tint(accent)
            .id(accent)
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
                .onChange(of: coversWhileCaptured) { _, on in
                    appState.secretReveal.coversWhileCaptured = on
                    appState.writeQuickInsert()
                }
            Toggle("Hide clip contents now", isOn: hiddenByHand)
                .accessibilityIdentifier(MobileAccessibilityID.hideContentsToggle)
            Toggle("Strip photo metadata when dragging out", isOn: $stripMetadataOnDragOut)
                .accessibilityIdentifier(MobileAccessibilityID.stripDragMetadataToggle)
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

    private var hiddenByHand: Binding<Bool> {
        Binding(
            get: { appState.secretReveal.isHiddenByHand },
            set: { appState.secretReveal.isHiddenByHand = $0 }
        )
    }
}
