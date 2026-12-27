// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

// MARK: - View model

/// Drives the HUD view — updated by AppDelegate as the stack advances.
@MainActor
@Observable
final class StackHUDViewModel {
    var progress: String = ""
    var preview: String = ""
    var totalCount: Int = 0
    /// True when the next clip is pasted by the person's own ⌘V, false when ⇧⌘V pastes it.
    var pastesWithCommandV = true
    /// What to press, from `StackHint`: the person's ⌘V, or the key bound to Open the shelf.
    var hint = ""
    /// The key pressed after each clip (ADR 0009); offered only when the person's own ⌘V pastes, which is when Pesto
    /// may post keys.
    var advanceKey: StackAdvanceKey = .none
    var isCovered = false
    var onCancel: (() -> Void)?
    var onChooseAdvanceKey: ((StackAdvanceKey) -> Void)?

    func update(stack: PasteStack) {
        totalCount = stack.count
        if stack.isComplete {
            progress = "Done"
            preview = String(localized: "All \(stack.count) clips pasted")
        } else {
            progress = stack.progressLabel
            preview = stack.current.map { $0.label ?? $0.previewText } ?? ""
        }
    }
}

// MARK: - HUD view

struct StackHUDView: View {
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorSchemeContrast) private var contrast
    @State var model: StackHUDViewModel

    private var hidesPreview: Bool {
        model.isCovered && model.progress != "Done"
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        HStack(spacing: 10) {
            Image(systemName: model.progress == "Done" ? "checkmark.circle.fill" : "square.stack.3d.up.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(model.progress == "Done" ? Color.green : accent)
                .contentTransition(Motion.reduceMotion ? .identity : .symbolEffect(.replace))

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(model.progress == "Done" ? "All pasted" : "Pasting \(model.progress)")
                        // Text size capped: a fixed-size 300x54 NSPanel like ToastView's.
                            .scaledFont(size: 12, weight: .semibold, maxScale: 1.3)
                            .foregroundStyle(.primary)

                    if model.progress != "Done" {
                        Text("· \(model.hint)")
                            .scaledFont(size: 11, maxScale: 1.3)
                            .pestoQuiet()
                            .accessibilityLabel(model.hint)
                    }
                }

                if hidesPreview {
                    HStack(spacing: 4) {
                        Image(systemName: "eye.slash")
                            .accessibilityHidden(true)
                        Text("Contents hidden")
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .scaledFont(size: 11, maxScale: 1.3)
                    .pestoQuiet()
                    .transition(.identity)
                } else {
                    Text(model.preview)
                        .scaledFont(size: 11, maxScale: 1.3)
                        .pestoQuiet()
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .transition(.identity)
                }
            }

            if model.progress != "Done" {
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    if model.pastesWithCommandV {
                        advanceKeyMenu
                    }
                    Button("Cancel") { model.onCancel?() }
                        .buttonStyle(.pestoLink)
                        .scaledFont(size: 11, maxScale: 1.3)
                        .accessibilityIdentifier(AccessibilityID.stackCancelButton)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minWidth: 340, maxWidth: 340, minHeight: 54, alignment: .leading)
        .background {
            shape.fill(Color.opaqueSurface.opacity(0.92)).adaptiveMaterialBackground(in: shape)
        }
        .overlay(
            shape.strokeBorder(.primary.opacity(contrast == .increased ? 0.4 : 0.14), lineWidth: 1)
        )
        .animation(Motion.animation(.pestoMove), value: model.progress)
    }

    private var advanceKeyMenu: some View {
        Menu {
            ForEach(StackAdvanceKey.allCases, id: \.self) { key in
                Toggle(key.menuTitle, isOn: Binding(
                    get: { model.advanceKey == key },
                    set: { chosen in
                        guard chosen else { return }
                        model.advanceKey = key
                        model.onChooseAdvanceKey?(key)
                    }
                ))
            }
        } label: {
            Text("Then: \(model.advanceKey == .none ? "—" : model.advanceKey.menuTitle)")
        }
        .menuStyle(.button)
        .buttonStyle(.pestoLink)
        .menuIndicator(.hidden)
        .scaledFont(size: 11, maxScale: 1.3)
        .fixedSize()
        .help("The key Pesto presses after each clip, so the next ⌘V goes to the next field")
        .accessibilityLabel("After each clip, press \(model.advanceKey.menuTitle)")
        .accessibilityIdentifier(AccessibilityID.stackAdvanceKeyMenu)
    }
}

extension StackAdvanceKey {
    var menuTitle: String {
        switch self {
        case .none: String(localized: "Nothing")
        case .tab: String(localized: "Tab")
        case .return: String(localized: "Return")
        }
    }
}

// MARK: - Controller

/// Manages the lifecycle of the stack progress HUD.
///
/// The HUD is shown when a stack is activated and dismissed when it is complete
/// (either all items pasted or the stack is cancelled). It updates in place
/// as `advance()` is called — no recreate needed.
@MainActor
final class StackHUDWindowController {
    private var panel: NSPanel?
    let viewModel = StackHUDViewModel()
    private var dismissTask: Task<Void, Never>?

    /// Called when the person presses Cancel on the HUD.
    var onCancel: (() -> Void)? {
        get { viewModel.onCancel }
        set { viewModel.onCancel = newValue }
    }

    func show(stack: PasteStack, pastesWithCommandV: Bool = false, isCovered: Bool = false) {
        viewModel.isCovered = isCovered
        viewModel.pastesWithCommandV = pastesWithCommandV
        viewModel.advanceKey = StackAdvanceKey(rawValue: AppDefaults.store.value(for: Setting.stackAdvanceKey)) ?? .none
        viewModel.onChooseAdvanceKey = { AppDefaults.store.set($0.rawValue, for: Setting.stackAdvanceKey) }
        viewModel.hint = StackHint.text(
            pastesWithCommandV: pastesWithCommandV, openShelf: GlobalShortcut.openShelf.binding(in: AppDefaults.store)
        )
        viewModel.update(stack: stack)
        announce(stack)
        if let panel {
            let size = measuredPanelSize()
            if panel.frame.size != size {
                panel.setContentSize(size)
                panel.contentView?.frame = NSRect(origin: .zero, size: size)
                positionPanel(panel)
            }
            panel.orderFront(nil)
            panel.invalidateShadow()
        } else {
            createPanel()
            slideIn()
        }
    }

    func setContentCovered(_ covered: Bool) {
        viewModel.isCovered = covered
    }

    func update(stack: PasteStack) {
        viewModel.update(stack: stack)
        announce(stack)
        if let panel {
            let size = measuredPanelSize()
            if panel.frame.size != size {
                panel.setContentSize(size)
                panel.contentView?.frame = NSRect(origin: .zero, size: size)
                positionPanel(panel)
            }
            panel.invalidateShadow()
        }

        if stack.isComplete {
            // Brief "Done" display before auto-dismiss.
            dismissTask?.cancel()
            dismissTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(1400))
                self?.hide()
            }
        }
    }

    private func announce(_ stack: PasteStack) {
        if stack.isComplete {
            StackAnnouncement.complete()
        } else {
            StackAnnouncement.progress(
                position: stack.currentIndex + 1, count: stack.items.count,
                hint: viewModel.hint
            )
        }
    }

    func hide() {
        dismissTask?.cancel()
        dismissTask = nil
        panel?.orderOut(nil)
        panel = nil
    }

    // MARK: - Private

    /// Drops in from the top edge, as Motion's `pestoMove` does for views; with Reduce Motion it just appears.
    private func slideIn() {
        guard let panel else { return }
        guard !Motion.reduceMotion else {
            panel.orderFront(nil)
            panel.invalidateShadow()
            return
        }
        let resting = panel.frame.origin
        panel.setFrameOrigin(NSPoint(x: resting.x, y: resting.y + 14))
        panel.alphaValue = 0
        panel.orderFront(nil)
        panel.invalidateShadow()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrameOrigin(resting)
            panel.animator().alphaValue = 1
        }
    }

    private func measuredPanelSize() -> NSSize {
        let hudView = StackHUDView(model: viewModel)
        let measured = SafeHostingView.measuredSize(pesto: hudView, in: CGSize(width: 340, height: 140))
        return NSSize(width: 340, height: max(measured.height, 54))
    }

    private func createPanel() {
        let hudView = StackHUDView(model: viewModel)
        let size = measuredPanelSize()
        let hosting = SafeHostingView(pesto: hudView)
        hosting.frame = NSRect(origin: .zero, size: size)
        SafeHostingView.clipRoundedCorners(hosting, radius: 14)

        let newPanel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        newPanel.isFloatingPanel = true
        newPanel.level = .floating
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = true
        newPanel.contentView = hosting
        positionPanel(newPanel)

        panel = newPanel
    }

    private func positionPanel(_ panel: NSPanel) {
        guard let screen = TargetScreen.current() ?? NSScreen.main else { return }
        let origin = FloatingWindowPlacement.stackHUDOrigin(panelSize: panel.frame.size, in: screen.visibleFrame)
        panel.setFrameOrigin(origin)
    }
}
