// SPDX-License-Identifier: MIT
import LocalAuthentication
import PestoCore
import SwiftUI

struct WelcomeKeepStep: View {
    let isActive: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    private var actionRow: LocalizedStringResource {
        isPad ? "Run it from Siri or Shortcuts." : "Run it from Siri, Shortcuts or the Action Button."
    }

    private var privacyLine: String {
        isPad
            ? String(localized: "iPad keeps your clipboard private, so Pesto adds a copy only when you ask.")
            : String(localized: "iPhone keeps your clipboard private, so Pesto adds a copy only when you ask.")
    }

    private var encryptedFootnote: String {
        isPad
            ? String(localized: "Private copies are never kept. Clips stay encrypted on this iPad.")
            : String(localized: "Private copies are never kept. Clips stay encrypted on this iPhone.")
    }

    private var dividerLeading: CGFloat {
        typeSize.isAccessibilitySize ? 16 : 56
    }

    var body: some View {
        WelcomePage(
            stepNumber: WelcomeStep.keep.rawValue,
            isActive: isActive,
            title: String(localized: "Keep what you copy"),
            line: privacyLine,
            showsBrand: true
        ) {
            WelcomeKeepArt(isActive: isActive)
        } content: {
            VStack(spacing: 0) {
                WelcomeRow(
                    symbol: "doc.on.clipboard",
                    title: "Paste",
                    text: "Press Paste in Pesto to add what you just copied."
                )
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                Divider().padding(.leading, dividerLeading).padding(.trailing, 16)
                WelcomeRow(
                    symbol: "square.and.arrow.up",
                    title: "Share",
                    text: "Share text, links and pictures to Pesto from any app."
                )
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                Divider().padding(.leading, dividerLeading).padding(.trailing, 16)
                WelcomeRow(
                    symbol: "plus.square.on.square",
                    title: "Add Clipboard to Pesto",
                    text: actionRow
                )
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .welcomeCard(radius: 16)
            .padding(.top, 2)

            Text(encryptedFootnote)
                .font(.footnote)
                .pestoQuiet()
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier(MobileAccessibilityID.welcomeKeepStep)
    }
}

struct WelcomeSetupStep: View {
    let isActive: Bool
    @Binding var isPresentingChildSheet: Bool
    @Environment(MobileAppState.self) private var appState
    @Environment(\.pestoAccent) private var accent
    @Environment(\.pestoCardFill) private var cardFill
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(Setting.linkPreviews) private var linkPreviews: Bool
    @AppStorage(Setting.biometricLockEnabled) private var lockEnabled: Bool
    @AppStorage(Setting.showsClipsOutsideWhileLocked) private var showsClipsOutside: Bool
    @ScaledMetric(relativeTo: .title3) private var scaledSyncBadgeSize: CGFloat = 42
    @State private var biometry = DeviceAuthenticationWords.biometry()
    @State private var showsQuickInsertSetup = false
    @State private var showsMoreOptions = false

    private var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    private var isSyncOn: Bool {
        appState.sync?.isEnabled == true
    }

    private var syncHeadline: String {
        isPad
            ? String(localized: "Sync with your Mac and iPhone")
            : String(localized: "Sync with your Mac and iPad")
    }

    private var syncSymbol: String {
        isPad ? "macbook.and.ipad" : "macbook.and.iphone"
    }

    private var syncBadgeSize: CGFloat {
        min(scaledSyncBadgeSize, 52)
    }

    private var rowVerticalPadding: CGFloat {
        isPad ? 8 : 12
    }

    var body: some View {
        WelcomePage(
            stepNumber: WelcomeStep.setup.rawValue,
            isActive: isActive,
            title: String(localized: "Set up Pesto"),
            line: String(localized: "You can change any of these later in Settings.")
        ) {
            EmptyView()
        } content: {
            syncCallout
            settingsSection
        }
        .tint(accent)
        .follows(appState.quickInsertStatus)
        .onChange(of: showsQuickInsertSetup || showsMoreOptions) { _, open in
            isPresentingChildSheet = open
        }
        .sheet(isPresented: $showsQuickInsertSetup) {
            QuickInsertSetupSheet()
        }
        .sheet(isPresented: $showsMoreOptions) {
            MobileOnboardingMoreOptions()
        }
        .accessibilityIdentifier(MobileAccessibilityID.welcomeSetupStep)
    }

    private var syncCallout: some View {
        VStack(alignment: .leading, spacing: isPad ? 9 : 12) {
            if isSyncOn {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Sync is on")
                            .font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Your clips stay in step through your chosen sync folder. No server.")
                            .font(.footnote)
                            .pestoQuiet()
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            } else {
                let headerLayout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                headerLayout {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(accent.opacity(0.18))
                        Image(systemName: syncSymbol)
                            .resizable()
                            .scaledToFit()
                            .fontWeight(.semibold)
                            .foregroundStyle(accent)
                            .padding(9)
                    }
                    .frame(width: syncBadgeSize, height: syncBadgeSize)
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(syncHeadline)
                            .font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(
                            "Keep clips in step through a folder you choose, like iCloud Drive. " +
                                "Sealed so only your devices can open them."
                        )
                        .font(.footnote)
                        .pestoQuiet()
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }

                syncActionButton
            }
        }
        .padding(isPad ? 13 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .welcomeCallout(accent, radius: 18)
    }

    /// High-contrast secondary CTA inside the accent callout (>= 44 pt tall, >= 10:1 Light / 7:1 Dark contrast).
    private var syncActionButton: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let fill = cardFill ?? (scheme == .dark ? Color.white.opacity(0.12) : .white)
        return Button {
            appState.closeWelcome(startingSync: true)
        } label: {
            Text("Turn On Sync\u{2026}")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(shape.fill(fill))
                .overlay(shape.strokeBorder(accent.opacity(contrast == .increased ? 0.95 : 0.45), lineWidth: 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(MobileAccessibilityID.welcomeTurnOnSync)
    }

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: isPad ? 6 : 8) {
            Text("Check these settings")
                .font(.footnote.weight(.medium))
                .pestoQuiet()
                .accessibilityAddTraits(.isHeader)
                .padding(.leading, 16)

            VStack(spacing: 0) {
                keyboardAutoFillRow
                Divider().padding(.horizontal, 16)
                Toggle(isOn: lockBinding) {
                    WelcomeChoiceText(
                        title: DeviceAuthenticationWords.lockToggleTitle(for: biometry),
                        caption: DeviceAuthenticationWords.lockCaption(
                            for: biometry,
                            canAuthenticate: lockEnabled || appState.historyLock.canAuthenticate,
                            showsClipsOutside: showsClipsOutside
                        )
                    )
                }
                .disabled(!lockEnabled && !appState.historyLock.canAuthenticate)
                .padding(.horizontal, 16)
                .padding(.vertical, rowVerticalPadding)
                .accessibilityIdentifier(MobileAccessibilityID.welcomeLock)

                Divider().padding(.horizontal, 16)
                Toggle(isOn: $linkPreviews) {
                    WelcomeChoiceText(
                        title: String(localized: "Load link previews"),
                        caption: String(localized: """
                        Pesto asks a link\u{2019}s site for its title and picture. \
                        The site sees your IP address.
                        """)
                    )
                }
                .padding(.horizontal, 16)
                .padding(.vertical, rowVerticalPadding)
                .accessibilityIdentifier(MobileAccessibilityID.welcomeLinkPreviews)

                Divider().padding(.horizontal, 16)
                moreOptionsRow
            }
            .welcomeCard(radius: 16)
        }
        .padding(.top, isPad ? 0 : 2)
    }

    private var keyboardAutoFillRow: some View {
        let isSetUp = appState.quickInsertStatus.isAnyOn
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        return Button {
            showsQuickInsertSetup = true
        } label: {
            layout {
                WelcomeChoiceText(
                    title: String(localized: "Keyboard & AutoFill"),
                    caption: String(localized: "Insert clips in any app without leaving it.")
                )
                if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                HStack(spacing: 6) {
                    Text(isSetUp ? String(localized: "On") : String(localized: "Set Up"))
                        .font(.subheadline.weight(isSetUp ? .medium : .regular))
                        .foregroundStyle(isSetUp ? accent : AdaptiveContrast.quiet(contrast))
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .pestoQuiet()
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, rowVerticalPadding)
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(WelcomeRowButtonStyle())
        .accessibilityIdentifier(MobileAccessibilityID.welcomeKeyboardAutoFill)
    }

    private var moreOptionsRow: some View {
        Button {
            showsMoreOptions = true
        } label: {
            HStack(spacing: 12) {
                WelcomeChoiceText(
                    title: String(localized: "More Options\u{2026}"),
                    caption: String(localized: "Universal Clipboard, how long to keep clips")
                )
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .pestoQuiet()
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, rowVerticalPadding)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(WelcomeRowButtonStyle())
        .accessibilityIdentifier(MobileAccessibilityID.welcomeMoreOptions)
    }

    private var lockBinding: Binding<Bool> {
        Binding(get: { lockEnabled }, set: { wantsOn in
            Task {
                if wantsOn { _ = await appState.turnOnHistoryLock() } else { _ = await appState.turnOffHistoryLock() }
            }
        })
    }
}

private struct WelcomeChoiceText: View {
    let title: String
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.body)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Text(caption)
                .font(.footnote)
                .pestoQuiet()
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
