// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// Small floating status toast — Tier 3 paste UX and update notices.
///
/// Non-modal, non-activating, auto-dismisses after `toast.visibleSeconds` with a 0.5 s fade.
/// Created fresh each time `ToastWindowController.show()` is called.
private struct ToastView: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let toast: StatusToast
    let onClick: (() -> Void)?
    @State private var isHovered = false

    private var symbolName: String {
        switch toast {
        case .manualPaste: toast.isClickable ? "hand.point.up.left" : "keyboard"
        case .updatesUnavailable: "arrow.triangle.2.circlepath"
        case .upToDate: "checkmark.circle"
        case .updateReady: "arrow.down.circle"
        case .filesGone: "doc.badge.clock"
        }
    }

    private var message: LocalizedStringKey {
        switch toast {
        case .manualPaste: toast.isClickable ? "Auto-paste is off. Click to turn it on." : "Press ⌘V to paste"
        case .updatesUnavailable: "This build does not check for updates."
        case .upToDate: "You\u{2019}re up to date."
        case .updateReady: "A new version is ready. Click to restart and update."
        case .filesGone: "Nothing pasted: those files were moved or deleted."
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        HStack(spacing: 8) {
            Image(systemName: symbolName)
                .font(.system(size: 13, weight: .medium))
                .pestoQuiet()
                .accessibilityHidden(true)
            Text(message)
                .scaledFont(size: 13, weight: .medium)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minWidth: 220, minHeight: 44)
        // An opaque card surface: the text holds 4.5:1 over a white or a black window behind it, and the accessibility
        // audit measures the surface, not whatever shows through a translucent one.
        .background {
            shape.fill(Color.opaqueSurface).adaptiveMaterialBackground(in: shape)
        }
        .overlay {
            if toast.isClickable, isHovered {
                shape.fill(Color.primary.opacity(0.06))
            }
        }
        .overlay(
            shape.strokeBorder(.primary.opacity(contrast == .increased ? 0.4 : 0.14), lineWidth: 1)
        )
        .contentShape(shape)
        .onHover { isHovered = $0 }
        .onTapGesture { onClick?() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(toast.isClickable ? .isButton : [])
        .accessibilityIdentifier(AccessibilityID.toast)
    }
}

/// Manages the lifecycle of a toast panel.
@MainActor
final class ToastWindowController {
    private var panel: NSPanel?
    /// Task-based dismissal so the cancellable work runs on the main actor
    /// without requiring DispatchWorkItem (whose block is @Sendable, not @MainActor).
    private var dismissTask: Task<Void, Never>?

    /// Set once the longer text has been shown, so the explanation appears once per launch.
    private(set) var hasExplainedAutoPaste = false

    func show(_ toast: ManualPasteToast = .pressCommandV, onClick: (() -> Void)? = nil) {
        if toast == .autoPasteIsOff { hasExplainedAutoPaste = true }
        show(.manualPaste(toast), onClick: onClick)
    }

    static func measuredSize(for toast: StatusToast, widest: CGFloat) -> NSSize {
        let view = ToastView(toast: toast, onClick: nil)
        let fit = SafeHostingView.measuredSize(pesto: view, in: CGSize(width: widest, height: 200))
        return NSSize(width: min(max(fit.width, 220), widest), height: max(fit.height, 44))
    }

    /// `anchor` is the menu bar icon's frame in screen coordinates (nil when the icon is hidden); a notice about a
    /// menu bar action appears under it.
    func show(_ toast: StatusToast, anchor: NSRect? = nil, holds: Bool = false, onClick: (() -> Void)? = nil) {
        dismissExisting()

        let screen = TargetScreen.current() ?? NSScreen.main
        let view = ToastView(toast: toast, onClick: onClick)
        let hostingView = SafeHostingView(pesto: view)
        hostingView.allowsFirstMouse = toast.isClickable
        // The text sets the width (a fixed width cut "This build does not check for updates." at larger text sizes).
        let widest = max(220, (screen?.visibleFrame.width ?? 800) - 48)
        let size = Self.measuredSize(for: toast, widest: widest)
        hostingView.frame = NSRect(origin: .zero, size: size)
        SafeHostingView.clipRoundedCorners(hostingView, radius: 10)

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = !toast.isClickable
        // Without these VoiceOver announces a borderless panel as "system dialog, group" (as for the shelf).
        panel.setAccessibilityRole(.window)
        panel.setAccessibilitySubrole(.floatingWindow)
        panel.setAccessibilityLabel(String(localized: "Pesto notice"))
        panel.contentView = hostingView

        if let screen {
            panel.setFrameOrigin(ToastPlacement.origin(
                for: toast.placement, size: size, visibleFrame: screen.visibleFrame, screenFrame: screen.frame,
                anchor: anchor
            ))
        }

        if Motion.reduceMotion {
            panel.alphaValue = 1
            panel.orderFront(nil)
            panel.invalidateShadow()
        } else {
            panel.alphaValue = 0
            panel.orderFront(nil)
            panel.invalidateShadow()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                panel.animator().alphaValue = 1
            }
        }
        self.panel = panel

        guard !holds else { return }
        scheduleDismiss(after: toast.visibleSeconds)
    }

    private func scheduleDismiss(after visibleSeconds: TimeInterval) {
        dismissTask = Task { @MainActor [weak self] in
            let fadeLead = Motion.reduceMotion ? 0.0 : 0.5
            let wait = max(0, visibleSeconds - fadeLead)
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self, let activePanel = self.panel else { return }
            if !Motion.reduceMotion {
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.5
                    activePanel.animator().alphaValue = 0
                }, completionHandler: nil)
                try? await Task.sleep(for: .seconds(0.5))
                guard !Task.isCancelled, self.panel === activePanel else { return }
            }
            self.dismissExisting()
        }
    }

    private func dismissExisting() {
        dismissTask?.cancel()
        dismissTask = nil
        panel?.orderOut(nil)
        panel = nil
    }
}
