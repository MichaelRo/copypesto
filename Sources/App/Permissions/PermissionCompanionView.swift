// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

@MainActor
@Observable
final class PermissionCompanionModel {
    private(set) var isGranted = false
    private(set) var offersHelp = false
    private(set) var isWelcomeOpen = false
    var size = CGSize(width: PermissionCompanionView.width, height: 300)

    /// Called four times a second: only a change may be assigned, or every view would redraw each time.
    func update(isGranted: Bool, offersHelp: Bool, isWelcomeOpen: Bool) {
        if self.isGranted != isGranted { self.isGranted = isGranted }
        if self.offersHelp != offersHelp { self.offersHelp = offersHelp }
        if self.isWelcomeOpen != isWelcomeOpen { self.isWelcomeOpen = isWelcomeOpen }
    }
}

struct PermissionCompanionView: View {
    static let width: CGFloat = 340

    let model: PermissionCompanionModel
    var style = AccessibilityPaneStyle()
    var bundle = Bundle.main.bundleURL
    let close: () -> Void
    let backToPesto: () -> Void
    @Environment(\.pestoAccent) private var accent
    @Environment(\.pestoSurface) private var surface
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
        .onAppear { announce() }
        .onChange(of: model.isGranted) { _, _ in announce() }
    }

    private var title: String {
        if model.isGranted { return String(localized: "Pesto can paste for you") }
        return switch style {
        case .list: String(localized: "Drag Pesto into the list")
        case .override: String(localized: "Add Pesto to this list")
        }
    }

    private func announce() {
        guard !model.isGranted else { return }
        Announcer.announce(String(
            localized: """
            System Settings is open. Click + under the list, choose Pesto in Applications, and turn it on. \
            Pesto\u{2019}s panel beside it has the steps.
            """
        ))
    }

    private var header: some View {
        HStack {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .frame(width: 28, height: 28)
                    .background(.primary.opacity(0.09), in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .help("Close")
            .accessibilityLabel("Close")
            .accessibilityIdentifier(AccessibilityID.permissionCompanionClose)
        }
    }

    // MARK: - Waiting

    @ViewBuilder
    private var steps: some View {
        switch style {
        case .list:
            tile(caption: String(localized: "Drag me into the list"))
            Text("Then turn on its switch and confirm with \(confirmation).")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Text("No drag? Click **+** and choose Pesto in Applications.").modifier(SmallPrint())
        case .override:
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
            .modifier(SmallPrint())
        }
        if model.offersHelp {
            Text("Already on? Take Pesto out of the list with **−**, then add it again.").modifier(SmallPrint())
        }
        HStack(spacing: 7) {
            Circle().fill(Color.statusWarning).frame(width: 8, height: 8).accessibilityHidden(true)
            Text("Waiting for access").modifier(SmallPrint())
            Spacer()
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([bundle]) }
                .buttonStyle(.pestoLink)
                .font(.callout)
                .frame(minHeight: 28)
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
        .background(accent.opacity(0.10), in: shape)
        .overlay(shape.strokeBorder(accent.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
        .overlay(AppDragSource(bundle: bundle))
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
                Text(model.isWelcomeOpen ? "You can close System Settings. Try it in the Pesto window."
                    : "You can close System Settings. The next clip you pick lands where you were typing.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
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

private struct SmallPrint: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.caption)
            .foregroundStyle(.primary.opacity(0.78))
            .fixedSize(horizontal: false, vertical: true)
    }
}
