// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
@preconcurrency import Quartz
import SwiftUI

@MainActor
final class OverlayWindowController {
    private let panel: OverlayPanel
    var overlayWindow: NSWindow {
        panel
    }

    private let appState: AppState
    var onClickOutside: (() -> Void)?
    private var clickMonitor: Any?
    private var dragEndMonitor: Any?
    private var resignKeyObserver: (any NSObjectProtocol)?
    private var appActivateObserver: (any NSObjectProtocol)?
    private var isHiding = false
    private var dragClearanceTimer: Timer?
    private var isRetakingKeyFocus = false
    private var dragClearancePhase = ShelfDragClearance.Phase.insidePanel
    private var dragClearanceIsLive = true
    /// Bumped by every show() so a hide animation that finishes after a re-show cannot order the panel out.
    private var showGeneration = 0
    private var pendingCompletion: (() -> Void)?
    /// Polls Accessibility trust state while the overlay is visible so the "Grant access"
    /// banner disappears within ~1 s of the user granting permission in System Settings,
    /// without requiring a Pesto restart. There's no public macOS API to observe AX grants.
    /// DispatchSourceTimer (not Foundation.Timer): a runloop Timer stops firing when the runloop leaves the default
    /// mode.
    private var axPollTimer: (any DispatchSourceTimer)?

    init(appState: AppState) {
        self.appState = appState
        panel = OverlayPanel()
        panel.title = String(localized: "Pesto clipboard history")
        panel.setAccessibilityLabel(String(localized: "Pesto clipboard history"))

        appState.onShelfBannerHeightChange = { [weak self] in self?.fitBanners() }
        let rootView = OverlayRootView()
            .environment(appState)
            .environment(\.shelfActions, appState.asShelfActions)
        let hostingView = SafeHostingView(pesto: rootView)
        // Suppress the blue accessibility/Liquid-Glass focus ring that macOS 26 draws
        // around the key window chrome. The panel is borderless; we draw our own shadow.
        hostingView.focusRingType = .none
        // Duplicates OverlayRootView's SwiftUI-level "Clipboard history" label one layer down, but
        // the hosting view is a distinct AX node and AccessibilityAuditTests fails if it is unnamed.
        hostingView.setAccessibilityLabel(String(localized: "Clipboard history"))
        panel.contentView = hostingView

        appState.onRestoreKeyFocus = { [weak self] in
            guard let self, self.appState.isOverlayVisible, !self.isHiding else { return }
            self.panel.makeKeyAndOrderFront(nil)
        }
        panel.onEscapeKey = { [weak appState] in
            Task { @MainActor in appState?.close() }
        }
        appState.onClipDragStarted = { [weak self] in self?.beginDragClearance() }
        appState.onDragEnded = { [weak self] in self?.retakeKeyFocus() }
    }

    /// After a drag out of a non-activating panel macOS hands the keyboard to the active app, and AppKit does not
    /// notice: it still counts the panel as key, so making it key does nothing. Pesto gives the keyboard up first. The
    /// pause is for macOS 15, where asking for it back at once is lost.
    private func retakeKeyFocus() {
        guard appState.isOverlayVisible, !isHiding, !isRetakingKeyFocus else { return }
        guard NSWorkspace.shared.frontmostApplication != .current else { return panel.makeKeyAndOrderFront(nil) }
        let generation = showGeneration
        isRetakingKeyFocus = true
        NSApp.deactivate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            isRetakingKeyFocus = false
            guard showGeneration == generation, appState.isOverlayVisible, !isHiding else { return }
            panel.makeKeyAndOrderFront(nil)
        }
    }

    static func shouldDismissAfterDrag(phase: ShelfDragClearance.Phase) -> Bool {
        if case .cleared = phase { return true }
        return false
    }

    /// Lays the shelf out once while it is hidden, so the first open is not the first time SwiftUI builds it
    /// (`ShelfPrewarm`).
    /// The panel is not ordered in: nothing is drawn, and `show()` sets the frame again.
    func prewarmLayout() {
        guard !panel.isVisible, !appState.isOverlayVisible else { return }
        let interval = PerfSignposts.shelf.begin("prewarmLayout")
        panel.setFrame(BottomShelfPositioning.frame(banners: appState.shelfTopOverflow), display: false)
        panel.contentView?.layoutSubtreeIfNeeded()
        interval.end()
    }

    /// A banner came or went while the shelf is open: the panel takes its new height at once, so the cards and the
    /// Undo offer under them stay inside it. Only the frame moves, never a layer transform (see this folder's notes).
    private func fitBanners() {
        // While it opens the panel is not visible yet, but the content measures itself then: a banner present from
        // the start (an import offer) arrived before `isVisible` and the panel kept the shorter height.
        guard !isHiding, panel.isVisible || appState.isOverlayVisible else { return }
        // The display the shelf is on, not the frontmost app's now: focus may have moved to another display since it
        // opened, and asking again moved the shelf there.
        panel.setFrame(
            BottomShelfPositioning.frame(for: panel.screen, banners: appState.shelfTopOverflow), display: true
        )
    }

    func show() {
        PerfSignposts.shelf.begin("overlayShow").endAfterNextCommit()
        isHiding = false
        showGeneration += 1
        panel.contentView?.layer?.removeAnimation(forKey: "hideOverlay")
        panel.contentView?.layer?.removeAnimation(forKey: "dragClearanceOpacity")
        dragClearanceIsLive = true
        let frame = BottomShelfPositioning.frame(banners: appState.shelfTopOverflow)
        panel.setFrame(frame, display: false)
        // Laying the content out measures the block above the row (a banner present from the start), and that
        // measure arrives before the shelf counts as open; size the panel by it now, or it keeps the shorter height.
        panel.contentView?.layoutSubtreeIfNeeded()
        let measured = BottomShelfPositioning.frame(banners: appState.shelfTopOverflow)
        if measured != frame { panel.setFrame(measured, display: false) }
        // Keep panel fully opaque — layer opacity drives the fade so we never touch
        // NSAnimatablePropertyContainer (panel.animator()), which would spin up NSAnimation
        // machinery and re-trigger the CA transaction / windowDidLayout crash.
        panel.alphaValue = 1
        panel.ignoresMouseEvents = false
        dragClearanceTimer?.invalidate()
        dragClearanceTimer = nil

        // makeKeyAndOrderFront is required (not orderFrontRegardless) so .onKeyPress(.escape)
        // in SwiftUI fires. FocusRestoration.capture() was already called before show().
        panel.makeKeyAndOrderFront(nil)

        guard let layer = panel.contentView?.layer else { return }

        // Set model layer to final state; animation starts FROM the initial values.
        // When the animation is removed on completion, the presentation falls back to
        // model state (opacity=1, translation=0) — no fill-mode hacks needed.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = 1
        layer.transform = CATransform3DIdentity
        CATransaction.commit()

        let slide = CABasicAnimation(keyPath: "transform.translation.y")
        slide.fromValue = BottomShelfPositioning.position.slideOffset(height: panel.frame.height)

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0

        let group = CAAnimationGroup()
        group.animations = PanelMotion.slides(reduceMotion: PanelMotion.systemReduceMotion) ? [slide, fade] : [fade]
        group.duration = 0.25
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.35, 0.75, 0.35, 1.0)
        group.fillMode = .backwards // hold fromValue at t=0 before animation runs
        group.isRemovedOnCompletion = true

        layer.add(group, forKey: "showOverlay")
        installMonitorsAndObservers()
        startAXPolling()
    }

    func hide(immediately: Bool = false, completion: (() -> Void)? = nil) {
        if isHiding {
            // Animation already in flight — chain completion so it fires after the current one.
            if let completion {
                let prior = pendingCompletion
                pendingCompletion = {
                    prior?()
                    completion()
                }
            }
            return
        }
        isHiding = true
        dragClearanceTimer?.invalidate()
        dragClearanceTimer = nil
        let hideGeneration = showGeneration
        HoverCardHost.shared.dismissAll()
        removeClickMonitor()
        stopAXPolling()
        let panelRef = panel
        let alreadyCleared = !dragClearanceIsLive
        dragClearanceIsLive = true
        panelRef.ignoresMouseEvents = false
        panelRef.contentView?.layer?.removeAnimation(forKey: "dragClearanceOpacity")
        guard let layer = panelRef.contentView?.layer, !immediately, !alreadyCleared else {
            panelRef.orderOut(nil)
            if let layer = panelRef.contentView?.layer {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.opacity = 1
                CATransaction.commit()
            }
            isHiding = false
            completion?()
            return
        }

        let startingOpacity = layer.presentation()?.opacity ?? 1
        // Set model layer to final opacity ONLY — deliberately do NOT set layer.transform
        // here. Setting a non-identity transform with setDisableActions(true) causes AppKit
        // to create a _NSWindowTransformAnimation to synchronize the window server with the
        // layer's visual position. On macOS 26 that internal animation crashes with SIGSEGV
        // (use-after-free in its dealloc) when it is drained from the autorelease pool during
        // the same CA transaction flush that fires this hide animation's completion block —
        // the completion block (which contains the paste trigger) never runs.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = 0
        CATransaction.commit()

        let slide = CABasicAnimation(keyPath: "transform.translation.y")
        slide.fromValue = 0
        // Explicit toValue instead of relying on model state.
        slide.toValue = BottomShelfPositioning.position.slideOffset(height: panel.frame.height)

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = startingOpacity
        // opacity toValue is the model value (0)

        let group = CAAnimationGroup()
        group.animations = PanelMotion.slides(reduceMotion: PanelMotion.systemReduceMotion) ? [slide, fade] : [fade]
        group.duration = PanelMotion.hideDuration
        group.timingFunction = CAMediaTimingFunction(name: .easeIn)
        // fillMode = .forwards keeps the slide's final transform (the panel height) visible until we
        // explicitly remove the animation in the completion block. isRemovedOnCompletion = false
        // prevents the auto-snap-back that would reveal the panel position before orderOut.
        group.fillMode = .forwards
        group.isRemovedOnCompletion = false

        // CATransaction completion fires after all animations in this transaction finish.
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            // CATransaction completion blocks always fire on the main thread.
            MainActor.assumeIsolated {
                self?.finishHide(layer: layer, panel: panelRef, generation: hideGeneration, completion: completion)
            }
        }
        layer.add(group, forKey: "hideOverlay")
        CATransaction.commit()
    }

    private func finishHide(
        layer: CALayer,
        panel panelRef: NSPanel,
        generation: Int,
        completion: (() -> Void)?
    ) {
        let queued = { [self] in
            let queued = pendingCompletion
            pendingCompletion = nil
            queued?()
        }
        guard showGeneration == generation else {
            layer.removeAnimation(forKey: "hideOverlay")
            completion?()
            queued()
            return
        }
        // Remove the animation BEFORE orderOut. Since opacity model = 0, the panel is
        // invisible when the transform snaps from the offset back to identity — no visual flash.
        layer.removeAnimation(forKey: "hideOverlay")
        panelRef.orderOut(nil)
        // Reset layer to neutral so show() starts from a clean state.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = 1
        layer.transform = CATransform3DIdentity
        CATransaction.commit()
        isHiding = false
        // Fire after orderOut so the target window has reclaimed key status.
        completion?()
        // Run any completion that arrived while this hide was in flight.
        queued()
    }

    // MARK: - Private

    private func installMonitorsAndObservers() {
        installClickMonitor()
        installDragEndMonitor()
        installResignKeyObserver()
        installAppActivateObserver()
    }

    func shouldDismissForClick(at screenPoint: NSPoint) -> Bool {
        if panel.frame.contains(screenPoint) { return false }
        if panel.childWindows?.contains(where: { $0.isVisible && $0.frame.contains(screenPoint) }) == true {
            return false
        }
        if appState.keepsShelfOpenForModal { return false }
        if QLPreviewPanel.sharedPreviewPanelExists(),
           let ql = QLPreviewPanel.shared(),
           ql.isVisible,
           ql.dataSource != nil,
           ql.frame.contains(screenPoint)
        {
            return false
        }
        if NSApp.windows.contains(where: {
            ($0 is AIResultPanel || $0.identifier?.rawValue == AccessibilityID.textEditWindow)
                && $0.isVisible
                && $0.frame.contains(screenPoint)
        }) {
            return false
        }
        return true
    }

    func shouldDismissOnResignKey(keyWindow: NSWindow? = NSApp.keyWindow) -> Bool {
        guard appState.isOverlayVisible, !isHiding, !appState.isDragging, !isRetakingKeyFocus else { return false }
        if appState.keepsShelfOpenForModal { return false }
        if let key = keyWindow {
            if panel.childWindows?.contains(key) == true
                || key is QLPreviewPanel
                || key is AIResultPanel
                || key.identifier?.rawValue == AccessibilityID.textEditWindow
            {
                return false
            }
        }
        if QLPreviewPanel.sharedPreviewPanelExists(),
           let ql = QLPreviewPanel.shared(),
           ql.isVisible,
           ql.dataSource != nil
        {
            return false
        }
        return true
    }

    func shouldDismissOnExternalAppActivation(bundleID: String?) -> Bool {
        guard appState.isOverlayVisible, !isHiding, !appState.isDragging, !isRetakingKeyFocus else { return false }
        if appState.keepsShelfOpenForModal { return false }
        guard let bundleID, bundleID != Bundle.main.bundleIdentifier else { return false }
        return true
    }

    private func installClickMonitor() {
        guard clickMonitor == nil else { return }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            guard let self else { return }
            let mouse = NSEvent.mouseLocation
            guard self.shouldDismissForClick(at: mouse) else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.appState.clearDragState() // clear stale drag state if any
                self.onClickOutside?()
            }
        }
    }

    private func installDragEndMonitor() {
        guard dragEndMonitor == nil else { return }
        dragEndMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            guard let self, self.appState.isDragging, self.appState.draggingItemID != nil else { return }
            Task { @MainActor [weak self] in
                guard let self, self.appState.draggingItemID != nil else { return }
                self.appState.isDragging = false
                self.appState.draggingItemID = nil
                self.onClickOutside?()
            }
        }
    }

    private func installResignKeyObserver() {
        guard resignKeyObserver == nil else { return }
        resignKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.shouldDismissOnResignKey() else { return }
                self.onClickOutside?()
            }
        }
    }

    private func installAppActivateObserver() {
        guard appActivateObserver == nil else { return }
        appActivateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let activatedBundleID = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .bundleIdentifier
            MainActor.assumeIsolated {
                guard let self, self.shouldDismissOnExternalAppActivation(bundleID: activatedBundleID) else { return }
                self.onClickOutside?()
            }
        }
    }

    private func startAXPolling() {
        guard axPollTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 1.0, repeating: 1.0)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.appState.recheckAccessibility()
        }
        timer.resume()
        axPollTimer = timer
    }

    private func stopAXPolling() {
        axPollTimer?.cancel()
        axPollTimer = nil
    }

    private func removeClickMonitor() {
        if let monitor = clickMonitor {
            NSEvent.removeMonitor(monitor)
            clickMonitor = nil
        }
        if let monitor = dragEndMonitor {
            NSEvent.removeMonitor(monitor)
            dragEndMonitor = nil
        }
        if let obs = resignKeyObserver {
            NotificationCenter.default.removeObserver(obs)
            resignKeyObserver = nil
        }
        if let obs = appActivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            appActivateObserver = nil
        }
    }
}

private extension OverlayWindowController {
    /// The shelf stays live while the dragged clip is inside it, then becomes invisible and click-through so the app
    /// behind it, an input box under the glass, can take the drop; the chip strip comes back live when the pointer
    /// returns to it (`ShelfDragClearance`). The button state is read directly because a drag session swallows the
    /// mouse events.
    func beginDragClearance() {
        // Never hijack a drag started from the Floating Window while the bottom shelf is closed.
        guard appState.isOverlayVisible, !isHiding else { return }
        dragClearanceTimer?.invalidate()
        dragClearancePhase = .insidePanel
        dragClearanceIsLive = true
        panel.ignoresMouseEvents = false
        if let layer = panel.contentView?.layer {
            layer.removeAnimation(forKey: "dragClearanceOpacity")
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.opacity = 1
            CATransaction.commit()
        }
        let timer = Timer(timeInterval: 0.016, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            MainActor.assumeIsolated { self.updateDragClearance() }
        }
        timer.tolerance = 0.004
        RunLoop.main.add(timer, forMode: .common)
        dragClearanceTimer = timer
        updateDragClearance()
    }

    func updateDragClearance() {
        guard NSEvent.pressedMouseButtons & 1 == 1 else { return endDragClearance() }
        let step = ShelfDragClearance.step(
            pointer: NSEvent.mouseLocation,
            panelFrame: panel.frame,
            phase: dragClearancePhase,
            now: ProcessInfo.processInfo.systemUptime
        )
        dragClearancePhase = step.phase
        guard step.isLive != dragClearanceIsLive else { return }
        applyDragClearanceLive(step.isLive)
    }

    func applyDragClearanceLive(_ isLive: Bool) {
        dragClearanceIsLive = isLive
        panel.ignoresMouseEvents = !isLive
        guard let layer = panel.contentView?.layer else {
            panel.alphaValue = isLive ? 1 : 0
            return
        }
        let targetOpacity: Float = isLive ? 1 : 0
        if PanelMotion.systemReduceMotion {
            layer.removeAnimation(forKey: "dragClearanceOpacity")
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.opacity = targetOpacity
            CATransaction.commit()
            return
        }
        let currentOpacity = layer.presentation()?.opacity ?? layer.opacity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = targetOpacity
        CATransaction.commit()
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = currentOpacity
        fade.toValue = targetOpacity
        fade.duration = 0.09
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "dragClearanceOpacity")
    }

    /// A shelf that is closing after a drop into another app stays out of the way so the target app keeps keyboard
    /// focus; one whose drag ended or cancelled inside the shelf comes back and retakes the keyboard. The drag flags
    /// are cleared after the drop handlers have had their 0.2 s (they run on mouse-up and read `draggingItemID`), and
    /// only if this drag is still the current one.
    func endDragClearance() {
        dragClearanceTimer?.invalidate()
        dragClearanceTimer = nil
        let endedDragID = appState.draggingItemID
        let endedOutside = Self.shouldDismissAfterDrag(phase: dragClearancePhase)
        let generation = showGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self else { return }
            if let endedDragID, appState.draggingItemID == endedDragID {
                appState.draggingItemID = nil
                if appState.draggingPinboardID == nil { appState.isDragging = false }
            }
            guard showGeneration == generation, dragClearanceTimer == nil, !isHiding, appState.isOverlayVisible else {
                return
            }
            if endedOutside {
                appState.close()
                return
            }
            if !dragClearanceIsLive {
                applyDragClearanceLive(true)
            } else {
                panel.ignoresMouseEvents = false
            }
            appState.onDragEnded?()
        }
    }
}
