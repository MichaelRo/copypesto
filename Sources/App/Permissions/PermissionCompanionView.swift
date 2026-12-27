// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

@MainActor
@Observable
final class PermissionCompanionModel {
    private(set) var stage = PermissionCompanion.Stage.listedOff
    private(set) var offersHelp = false
    private(set) var isWelcomeOpen = false
    /// The welcome is about to come forward by itself, so there is no button to reach for.
    private(set) var returnsByItself = false
    @ObservationIgnored var resized: (() -> Void)?
    var size = CGSize(width: PermissionCompanionView.width, height: 300) {
        didSet { if size != oldValue { resized?() } }
    }

    var isGranted: Bool {
        stage == .granted || stage == .alreadyOn
    }

    /// Called four times a second: only a change may be assigned, or every view would redraw each time.
    func update(
        stage: PermissionCompanion.Stage, offersHelp: Bool = false, isWelcomeOpen: Bool = false,
        returnsByItself: Bool = false
    ) {
        if self.stage != stage { self.stage = stage }
        if self.offersHelp != offersHelp { self.offersHelp = offersHelp }
        if self.isWelcomeOpen != isWelcomeOpen { self.isWelcomeOpen = isWelcomeOpen }
        if self.returnsByItself != returnsByItself { self.returnsByItself = returnsByItself }
    }
}

struct PermissionCompanionView: View {
    static let width: CGFloat = 340

    let model: PermissionCompanionModel
    var style = AccessibilityPaneStyle()
    var bundle = Bundle.main.bundleURL
    var openSettings: () -> Void = {}
    let close: () -> Void
    let backToPesto: () -> Void
    @State private var tileIsHovered = false
    @State private var tileIsDragged = false
    @State private var closeIsHovered = false
    @Environment(\.pestoAccent) private var accent
    @Environment(\.pestoSurface) private var surface
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    private var confirmation: String {
        switch LockMethod.current().biometryType {
        case .touchID: String(localized: "Touch ID or your password")
        default: String(localized: "your password")
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(alignment: .leading, spacing: 11) {
            header
            if model.isGranted { success } else { steps }
        }
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(surface, in: shape)
        .overlay(shape.strokeBorder(.primary.opacity(contrast == .increased ? 0.7 : 0.15)))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { model.size = $0 }
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.permissionCompanion)
        .onAppear { announceSteps(opening: true) }
        .onChange(of: model.stage) { if model.isGranted { announceGrant() } else { announceSteps() } }
        .onChange(of: model.offersHelp) { _, offered in if offered { Announcer.announce(Self.help) } }
    }

    private var title: String {
        switch model.stage {
        case .openTheList: String(localized: "Open the Accessibility list")
        case .listedOff: String(localized: "Pesto is in the list, switched off")
        case .findSwitch, .checkSwitch: String(localized: "Turn on Pesto\u{2019}s switch")
        case .stillOff: String(localized: "Pesto isn\u{2019}t on yet")
        case .turnedOff: String(localized: "Auto-paste is off again")
        case .add: String(localized: "Add Pesto to this list")
        case .granted: String(localized: "Pesto can paste for you")
        case .alreadyOn: String(localized: "Auto-paste is already on")
        }
    }

    /// What just happened, for the two stages where something did.
    private var news: String? {
        switch model.stage {
        case .stillOff: String(localized: "The list changed, but Pesto is still off.")
        case .turnedOff: String(localized: "Pesto was switched off or taken out of the list.")
        default: nil
        }
    }

    private var switchStep: String {
        model.stage == .listedOff
            ? String(localized: "Turn on its switch and confirm with \(confirmation).")
            : String(localized: "Find Pesto in the list, turn on its switch and confirm with \(confirmation).")
    }

    private static let help = String(
        localized: "Is Pesto\u{2019}s switch already on? Take Pesto out of the list with −, then add it again."
    )

    private func announceSteps(opening: Bool = false) {
        guard !model.isGranted else { return }
        let steps = switch (model.stage, style) {
        case (.openTheList, _):
            String(localized: "System Settings didn\u{2019}t open. Choose Open System Settings.")
        case (_, .list):
            String(
                localized: """
                Turn on Pesto\u{2019}s switch. If you don\u{2019}t see Pesto, click + under the list and choose it in \
                Applications.
                """
            )
        case (_, .override):
            String(
                localized: """
                Click + under the list, choose Pesto in Applications, click Open, choose Override System \
                Protections, then confirm.
                """
            )
        }
        let opened = opening && model.stage != .openTheList ? String(localized: "System Settings is open.") : nil
        Announcer.announce([opened, "\(title).", news, steps].compactMap(\.self).joined(separator: " "))
    }

    /// The welcome says it when it is open: one voice, not two.
    private func announceGrant() {
        guard !model.isWelcomeOpen else { return }
        Announcer.announce(String(localized: "Accessibility is on. Pesto can paste for you."), priority: .high)
    }

    private var header: some View {
        HStack {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .frame(width: 28, height: 28)
                    .background(.primary.opacity(closeIsHovered ? 0.18 : 0.09), in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .onHover { closeIsHovered = $0 }
            .help("Close")
            .accessibilityLabel("Close")
            .accessibilityIdentifier(AccessibilityID.permissionCompanionClose)
        }
    }

    // MARK: - Waiting

    @ViewBuilder
    private var steps: some View {
        if model.stage == .openTheList { openTheList } else { guide }
    }

    @ViewBuilder
    private var openTheList: some View {
        Text("System Settings didn\u{2019}t open. Pesto\u{2019}s switch is in Privacy & Security, under Accessibility.")
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
        HStack {
            Spacer()
            Button("Open System Settings", action: openSettings)
                .buttonStyle(.pestoProminent)
                .controlSize(.large)
        }
    }

    @ViewBuilder
    private var guide: some View {
        if let news { Text(news).font(.callout).fixedSize(horizontal: false, vertical: true) }
        switch style {
        case .list:
            Text(switchStep)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            tile(caption: String(localized: "Don\u{2019}t see it? Drag me in"))
            Text("Or click **+** under the list and choose Pesto in Applications.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        case .override:
            Text("Pesto already in the list? Turn on its switch.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            numbered(1, Text("Click **+** under the list."))
            numbered(2, Text("Drag Pesto into the window that opens, or choose it in Applications. Click **Open**."))
            tile(caption: String(localized: "Drag me into the window"))
            numbered(3, Text("Choose **Override System Protections**."))
            numbered(4, Text("Confirm with \(confirmation)."))
            Text(
                """
                macOS will warn that Pesto could see what you type. The permission covers that too. Pesto asks for \
                it to paste for you, and doesn\u{2019}t record your typing.
                """
            )
            .font(.subheadline)
            .foregroundStyle(.primary.opacity(0.78))
            .fixedSize(horizontal: false, vertical: true)
        }
        HStack(spacing: 7) {
            Circle().fill(Color.welcomeAmber(scheme)).frame(width: 8, height: 8).accessibilityHidden(true)
            Text("Waiting for access").modifier(SmallPrint())
            Spacer()
            Button { NSWorkspace.shared.activateFileViewerSelecting([bundle]) } label: {
                Text("Show in Finder").frame(minHeight: 28).contentShape(.rect)
            }
            .buttonStyle(.pestoLink)
            .font(.callout)
        }
        if model.offersHelp {
            Text(Self.help).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func numbered(_ number: Int, _ text: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: "\(number).").monospacedDigit().foregroundStyle(.primary.opacity(0.7))
            text.fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }

    private func tile(caption: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: bundle.path)).resizable().frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 1) {
                Text("Pesto").fontWeight(.semibold)
                Text(caption).modifier(SmallPrint())
            }
            Spacer()
            Image(systemName: "hand.draw").font(.title3).foregroundStyle(accent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .opacity(tileIsDragged ? 0.4 : 1)
        .background(accent.opacity(tileIsHovered ? 0.18 : 0.10), in: shape)
        .overlay(shape.strokeBorder(accent.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
        .overlay(AppDragSource(bundle: bundle, onHover: { tileIsHovered = $0 }, onDrag: { tileIsDragged = $0 }))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pesto\u{2019}s icon, to drag into System Settings")
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier(AccessibilityID.permissionCompanionTile)
    }

    // MARK: - Done

    private var success: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 11) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
                Text(successText)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !model.returnsByItself {
                HStack {
                    Spacer()
                    Button(
                        model.isWelcomeOpen ? "Back to Pesto" : "Done",
                        action: model.isWelcomeOpen ? backToPesto : close
                    )
                    .buttonStyle(.pestoProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier(AccessibilityID.permissionCompanionBack)
                }
            }
        }
    }

    private var successText: LocalizedStringKey {
        if model.stage == .alreadyOn {
            return "You allowed Pesto before. A clip you pick lands where you were typing."
        }
        if model.returnsByItself { return "Taking you back to Pesto to try it\u{2026}" }
        return model.isWelcomeOpen ? "You can close System Settings. Try it in the Pesto window."
            : "You can close System Settings. The next clip you pick lands where you were typing."
    }
}

private struct SmallPrint: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.caption)
            .foregroundStyle(.primary.opacity(0.78))
            .fixedSize(horizontal: false, vertical: true)
    }
}
