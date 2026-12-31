// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// What the shelf offers once two or more clips are selected, as one floating capsule in the band under the cards.
/// It hugs its content and sits at the trailing edge, so Paste One by One and Delete stay put when Paste All comes and
/// goes.
struct SelectionActionBar: View {
    let count: Int
    /// Selected clips a search or a filter hides now.
    let hiddenCount: Int
    var isSearchActive: Bool = false
    let canPasteAll: Bool
    let onPasteAll: () -> Void
    let onPasteOneByOne: () -> Void
    let onDelete: () -> Void
    let pinPins: Bool
    let revealPlan: ShelfBulk.RevealPlan
    let sensitivityPlan: ShelfBulk.SensitivityPlan
    let canTreatAsSecret: Bool
    let collections: [CollectionRef]
    let onPin: () -> Void
    let onReveal: () -> Void
    let onSensitive: () -> Void
    let onTreatAsSecret: () -> Void
    let onMark: (ClipMark?) -> Void
    let onMove: (UUID?) -> Void
    let onNewCollection: () -> Void

    /// The capsule is 30 pt tall in the 46 pt band under the cards (half the lift room and the bottom slot), which
    /// leaves 8 pt above it and below it.
    static let bottomInset: CGFloat = (ShelfHeight.liftRoom / 2 + ShelfHeight.bottomSlot - 30) / 2

    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ViewThatFits(in: .horizontal) {
            capsule(showsHint: true, iconOnly: false)
            capsule(showsHint: false, iconOnly: false)
            capsule(showsHint: false, iconOnly: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Selection actions")
    }

    private func capsule(showsHint: Bool, iconOnly: Bool) -> some View {
        HStack(spacing: 0) {
            selectionState(showsHint: showsHint)
            divider
            actions(iconOnly: iconOnly)
        }
        .padding(.leading, 14)
        .padding([.vertical, .trailing], 3)
        .fixedSize(horizontal: true, vertical: false)
        .shelfCapsuleChrome()
    }

    private func selectionState(showsHint: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(.footnote, weight: .semibold))
                .foregroundStyle(accent)
                .accessibilityHidden(true)
            HStack(spacing: 4) {
                let ink: Color = colorScheme == .light ? Color.black.opacity(0.92) : .primary
                Text(verbatim: "\(count)")
                    .scaledFont(size: 12, weight: .semibold, maxScale: 1.3)
                    .foregroundStyle(ink)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(Motion.animation(.pestoQuick), value: count)
                Text(hiddenCount > 0 ? "selected, \(hiddenCount) not shown" : "selected")
                    .scaledFont(size: 12, weight: .medium, maxScale: 1.3)
                    .foregroundStyle(ink)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            // Spoken as the clips are picked by `SelectionAnnouncement`; the label is for a swipe onto the bar.
            .accessibilityLabel("\(CountText.clips(count)) selected")
            .accessibilityValue(hiddenCount > 0 ? Text("\(hiddenCount) not shown") : Text(verbatim: ""))
            .accessibilityHint(
                showsHint
                    ?
                    (isSearchActive ? "Press Option-Return to select, Escape to exit search" :
                        "Press Escape to clear")
                    : ""
            )
            if showsHint {
                clearHint.padding(.leading, 4)
            }
        }
    }

    private var clearHint: some View {
        HStack(spacing: 5) {
            if isSearchActive {
                Keycap(symbol: "\u{2325}\u{21A9}", size: .compact)
                Text("select")
                    .scaledFont(size: 11, maxScale: 1.3)
                    .foregroundStyle(.primary)
                Text("\u{00B7}")
                    .scaledFont(size: 11, maxScale: 1.3)
                    .pestoQuiet()
                Keycap(symbol: "esc", size: .compact)
                Text("exit search")
                    .scaledFont(size: 11, maxScale: 1.3)
                    .foregroundStyle(.primary)
            } else {
                Keycap(symbol: "esc", size: .compact)
                Text("to clear")
                    .scaledFont(size: 11, maxScale: 1.3)
                    .foregroundStyle(.primary)
            }
        }
        .accessibilityHidden(true)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.14))
            .frame(width: 1, height: 14)
            .padding(.horizontal, 10)
            .accessibilityHidden(true)
    }

    private struct BarAction {
        let title: LocalizedStringKey
        let icon: String
        let role: PestoCapsuleButtonStyle.Role
        let help: LocalizedStringKey
        var shortcut: String?
    }

    private func actions(iconOnly: Bool) -> some View {
        HStack(spacing: 4) {
            if canPasteAll {
                actionButton(
                    BarAction(
                        title: "Paste All", icon: "text.append", role: .primary,
                        help: "Join the selected clips and paste them at once (\u{2318}P)",
                        shortcut: "\u{2318}P"
                    ),
                    iconOnly: iconOnly, action: onPasteAll
                )
                .accessibilityIdentifier(AccessibilityID.pasteAllButton)
                .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .trailing)))
            }
            if count > 1 {
                actionButton(
                    BarAction(
                        title: "Paste One by One", icon: "square.stack.3d.up.fill",
                        role: canPasteAll ? .secondary : .primary,
                        help: "Paste one selected clip each time you press ⌘V (\u{21E7}\u{2318}P)",
                        shortcut: "\u{21E7}\u{2318}P"
                    ),
                    iconOnly: iconOnly, action: onPasteOneByOne
                )
                .accessibilityIdentifier(AccessibilityID.pasteOneByOneButton)
            }
            organizeActions
            actionButton(
                BarAction(
                    title: "Delete",
                    icon: "trash",
                    role: .destructive,
                    help: "Delete the selected clips (\u{232B})"
                ),
                iconOnly: iconOnly, action: onDelete
            )
            .accessibilityIdentifier(AccessibilityID.deleteSelectedButton)
        }
        .animation(Motion.animation(.pestoQuick), value: canPasteAll)
    }

    /// Pin, Move to Collection, Mark and Mark as Sensitive act on the whole selection, icon only to keep the bar short.
    @ViewBuilder
    private var organizeActions: some View {
        iconButton(
            pinPins ? "Pin" : "Unpin", icon: pinPins ? "pin" : "pin.slash", id: AccessibilityID.pinSelectedButton,
            action: onPin
        )
        Menu {
            Button("All (Remove from Collection)", systemImage: "tray.full") { onMove(nil) }
            Divider()
            ForEach(collections) { collection in
                Button(collection.name, systemImage: collection.symbolName) { onMove(collection.id) }
            }
            Divider()
            Button("New Collection\u{2026}", systemImage: "plus") { onNewCollection() }
        } label: {
            Label("Move to Collection", systemImage: "folder").labelStyle(.iconOnly)
        }
        .menuStyle(.button)
        .buttonStyle(.pestoCapsule(.secondary))
        .menuIndicator(.hidden)
        .help("Move the selected clips to a collection")
        .accessibilityIdentifier(AccessibilityID.moveSelectedMenu)
        Menu {
            ForEach(ClipMark.allCases, id: \.rawValue) { mark in
                Button { onMark(mark) } label: {
                    Label { Text(mark.name ?? mark.rawValue) } icon: { Image(nsImage: MarkMenuImage.make(mark)) }
                }
            }
            Divider()
            Button("Remove Color") { onMark(nil) }
        } label: {
            Label("Color", systemImage: "circle.fill").labelStyle(.iconOnly)
        }
        .menuStyle(.button)
        .buttonStyle(.pestoCapsule(.secondary))
        .menuIndicator(.hidden)
        .help("Color the selected clips")
        .accessibilityIdentifier(AccessibilityID.markSelectedMenu)
        if !revealPlan.isEmpty || !sensitivityPlan.targets.isEmpty || canTreatAsSecret {
            Menu {
                if !revealPlan.isEmpty {
                    Button(action: onReveal) {
                        Label(
                            revealPlan.willShow ? "Show" : "Hide Again",
                            systemImage: revealPlan.willShow ? "eye" : "eye.slash"
                        )
                    }
                    .keyboardShortcut("e", modifiers: .command)
                    if !sensitivityPlan.targets.isEmpty || canTreatAsSecret {
                        Divider()
                    }
                }
                if !sensitivityPlan.targets.isEmpty {
                    Button(action: onSensitive) {
                        Label(
                            sensitivityPlan.makeSensitive ? "Mark as Sensitive" : "Mark as Not Sensitive",
                            systemImage: sensitivityPlan.makeSensitive ? "eye.slash" : "eye"
                        )
                    }
                }
                if canTreatAsSecret {
                    Button(action: onTreatAsSecret) { Label("Treat as Secret", systemImage: "lock") }
                }
            } label: {
                Label("Privacy", systemImage: "hand.raised").labelStyle(.iconOnly)
            }
            .menuStyle(.button)
            .buttonStyle(.pestoCapsule(.secondary))
            .menuIndicator(.hidden)
            .help("Privacy for the selected clips (\u{2318}E shows or hides them)")
            .accessibilityIdentifier(AccessibilityID.privacySelectedMenu)
        }
    }

    private func iconButton(_ title: LocalizedStringKey, icon: String, id: String, action: @escaping () -> Void)
    -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).labelStyle(.iconOnly)
        }
        .buttonStyle(.pestoCapsule(.secondary))
        .help(title)
        .accessibilityIdentifier(id)
    }

    private func actionButton(_ spec: BarAction, iconOnly: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Label(spec.title, systemImage: spec.icon)
                    .scaledFont(size: 12, weight: .semibold, maxScale: 1.3)
                    .modifier(IconOnlyIf(iconOnly))
                if let shortcut = spec.shortcut, !iconOnly {
                    Text(shortcut)
                        .scaledFont(size: 10.5, weight: .medium, maxScale: 1.3)
                        .opacity(0.7)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.pestoCapsule(spec.role))
        .help(spec.help)
    }
}

private struct IconOnlyIf: ViewModifier {
    let iconOnly: Bool

    init(_ iconOnly: Bool) {
        self.iconOnly = iconOnly
    }

    func body(content: Content) -> some View {
        if iconOnly {
            content.labelStyle(.iconOnly)
        } else {
            content
        }
    }
}
