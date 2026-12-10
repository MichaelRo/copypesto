// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The detail's property chips, laid into its chip row after the collection: the color always, the expiry and the
/// privacy only once set. Each menu runs the card menu's own action, so Undo and the learned rules stay in one place.
struct ClipPropertyChipRow: View {
    let item: ClipboardItem
    let chips: ClipPropertyChips

    @Environment(MobileAppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.differentiateWithoutColorOverride) private var differentiateWithoutColorOverride

    var body: some View {
        colorChip
        if let expiry = chips.expiry { expiryChip(expiry) }
        if let privacy = chips.privacy { privacyChip(privacy) }
    }

    private var markDisplay: CardMarkDisplay? {
        CardMarkDisplay(
            mark: chips.mark,
            differentiateWithoutColor: differentiateWithoutColorOverride ?? differentiateWithoutColor,
            increaseContrast: contrast == .increased
        )
    }

    private var colorChip: some View {
        let display = markDisplay
        return Menu {
            MarkMenuItems(item: item)
        } label: {
            if let display {
                Label {
                    Text(display.mark.name ?? display.mark.rawValue)
                } icon: {
                    CardMarkDot(display: display, ring: .clear)
                }
            } else {
                Label("Color", systemImage: "circle")
            }
        }
        .buttonStyle(MobileChipStyle(
            isActive: false, tint: display.map { CardMarkDot.fill($0, dark: colorScheme == .dark) }
        ))
        .accessibilityLabel(display.map { Text("Color \($0.mark.name ?? $0.mark.rawValue)") } ?? Text("Color"))
        .accessibilityIdentifier(MobileAccessibilityID.clipColorChip)
    }

    @ViewBuilder
    private func expiryChip(_ expiry: ClipPropertyChips.Expiry) -> some View {
        let label = TimelineView(.periodic(from: .now, by: 60)) { _ in
            switch expiry {
            case .burnAfterPaste:
                Label("Burn After Paste", systemImage: "flame")
            case let .at(date):
                Label(
                    "Expires \(date.formatted(.relative(presentation: .numeric)))",
                    systemImage: "clock"
                )
            }
        }
        Group {
            if chips.changesExpiry {
                Menu { ClipExpiryMenuItems(item: item) } label: { label }
                    .buttonStyle(MobileChipStyle(isActive: false, tint: nil))
            } else {
                StaticChip { label }
            }
        }
        .accessibilityIdentifier(MobileAccessibilityID.clipExpiryChip)
    }

    @ViewBuilder
    private func privacyChip(_ privacy: ClipPropertyChips.Privacy) -> some View {
        let label = switch privacy.kind {
        case .sensitive: Label("Sensitive", systemImage: "eye.slash")
        case .secret: Label("Secret", systemImage: "lock")
        }
        Group {
            switch privacy.reversal {
            case .markNotSensitive:
                Menu {
                    Button("Mark as Not Sensitive", systemImage: "eye") {
                        appState.secretReveal.hideNSFW(item.id)
                        appState.toggleSensitive(item)
                    }
                } label: { label }
                    .buttonStyle(MobileChipStyle(isActive: false, tint: nil))
            case .notASecret:
                Menu {
                    Button("Not a Secret", systemImage: "lock.open") {
                        Task { await appState.showAsNotSecret(item) }
                    }
                } label: { label }
                    .buttonStyle(MobileChipStyle(isActive: false, tint: nil))
            case nil:
                StaticChip { label }
            }
        }
        .accessibilityIdentifier(MobileAccessibilityID.clipPrivacyChip)
    }
}

/// A chip that only says what is set: no menu, because the card menu offers no change from here, so it is drawn
/// as a status (an outline, no fill) rather than as a control that does nothing when tapped.
private struct StaticChip<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        content()
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, MobileChipStyle.horizontalInset)
            .frame(minHeight: 34)
            .overlay(Capsule().strokeBorder(Color.primary.opacity(contrast == .increased ? 0.45 : 0.18), lineWidth: 1))
            .frame(minHeight: TouchTarget.minimum)
            .accessibilityElement(children: .combine)
    }
}
