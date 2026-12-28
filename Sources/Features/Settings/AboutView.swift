// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// About Pesto: a compact native macOS card with the brand backdrop, wordmark, selectable version pill, tagline,
/// updates button, primary links, and support utilities. The backdrop sits behind the icon only, never behind text.
struct AboutView: View {
    static let windowSize = CGSize(width: 360, height: 492)

    @Environment(\.shelfActions) private var shelfActions: ShelfActionDispatcher
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage(Setting.appIcon) private var appIconRaw: String

    private var info: [String: Any] {
        Bundle.main.infoDictionary ?? [:]
    }

    private var versionLine: String {
        AppVersion.displayString(info: info)
    }

    private var copyright: String {
        info["NSHumanReadableCopyright"] as? String ?? ""
    }

    private static let links: [(title: LocalizedStringKey, url: URL?)] = [
        ("Website", URL(string: "https://copypesto.net/")),
        ("Release Notes", URL(string: "https://copypesto.net/releases/")),
        ("Privacy", URL(string: "https://copypesto.net/privacy/"))
    ]

    private static let sponsorURL = URL(string: "https://github.com/sponsors/MichaelRo")

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                BrandBackdropView()
                Image(AppIconChoice(stored: appIconRaw).previewImageName)
                    .resizable()
                    .frame(width: 104, height: 104)
                    .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
                    .settleOnAppear(.hop)
                    .accessibilityHidden(true)
            }
            .frame(height: 168)
            .frame(maxWidth: .infinity)

            VStack(spacing: 8) {
                Image("PestoWordmark")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 28)
                    .foregroundStyle(accent)
                    .accessibilityLabel(Text("Pesto"))
                    .accessibilityAddTraits(.isHeader)

                Text(versionLine)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AdaptiveContrast.quiet(contrast))
                    .textSelection(.enabled)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(.primary.opacity(0.06), in: Capsule())

                Text("You copied over it. Pesto kept it.")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 28)
            .padding(.top, 16)

            if let check = shelfActions.checkForUpdates {
                Button("Check for Updates\u{2026}", action: check)
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .padding(.top, 16)
            }

            HStack(spacing: 8) {
                ForEach(Array(Self.links.enumerated()), id: \.offset) { _, link in
                    if let url = link.url { Link(destination: url) { Text(link.title) } }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .padding(.top, 14)

            Link(destination: CompanionApps.iPhoneAppStore) {
                Label("Pesto for iPhone and iPad", systemImage: "iphone")
            }
            .buttonStyle(.pestoLink)
            .padding(.top, 10)
            .accessibilityIdentifier(AccessibilityID.aboutCompanionLink)

            Spacer(minLength: 12)

            Divider()
                .padding(.horizontal, 24)

            VStack(spacing: 6) {
                HStack(spacing: 14) {
                    if let notices = Bundle.main.url(forResource: "THIRD-PARTY-NOTICES", withExtension: "md") {
                        Button("Acknowledgments") { NSWorkspace.shared.open(notices) }
                    }
                    Button("Copy Diagnostics") {
                        shelfActions.writeText(DiagnosticsReport.text(DiagnosticsFacts.current()), false)
                        Announcer.announce(String(localized: "Diagnostics copied."))
                    }
                    .help("Copies Pesto and macOS versions and which switches are on, for a bug report. No clips.")
                    .accessibilityIdentifier(AccessibilityID.copyDiagnosticsButton)
                }

                HStack(spacing: 14) {
                    if let showWelcome = shelfActions.showWelcome {
                        Button("Show Welcome Screen", action: showWelcome)
                            .accessibilityIdentifier(AccessibilityID.showWelcomeButton)
                    }
                    if let sponsorURL = Self.sponsorURL {
                        Link("Support Pesto", destination: sponsorURL)
                            .help("Voluntary support on GitHub Sponsors.")
                    }
                }
            }
            .font(.callout)
            .buttonStyle(.pestoLink)
            .padding(.top, 12)

            Text(copyright)
                .font(.caption)
                .foregroundStyle(AdaptiveContrast.quiet(contrast))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 28)
                .padding(.top, 10)
                .padding(.bottom, 16)
        }
        .frame(width: Self.windowSize.width, height: Self.windowSize.height)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
