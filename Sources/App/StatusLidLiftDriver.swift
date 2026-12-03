// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

/// Plays the lid lift on the menu bar button (ADR 0101): a few image swaps on `MenuBarLidLift`'s schedule from a
/// main-actor task. It is an AppKit image swap, not a SwiftUI animation, so `Motion.animation` has nothing to route;
/// Reduce Motion is still honoured, through the lift's conditions and by cancelling when the setting changes.
@MainActor
final class StatusLidLiftDriver {
    private var lift = MenuBarLidLift()
    private var task: Task<Void, Never>?
    private var images: [String: NSImage] = [:]
    private var displayOptionsObserver: (any NSObjectProtocol)?
    private let button: () -> NSStatusBarButton?
    private let conditions: () -> MenuBarLidLift.Conditions
    private let restore: () -> Void

    /// `restore` puts back the image for the current state; the driver calls it when a lift ends or is cut short here.
    init(
        button: @escaping () -> NSStatusBarButton?,
        conditions: @escaping () -> MenuBarLidLift.Conditions,
        restore: @escaping () -> Void
    ) {
        self.button = button
        self.conditions = conditions
        self.restore = restore
        displayOptionsObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.reduceMotionMayHaveChanged() }
        }
    }

    func clipStored() {
        guard let steps = lift.clipStored(at: .now, conditions: conditions()) else { return }
        let clock = ContinuousClock()
        let began = clock.now
        task = Task { [weak self] in
            for step in steps {
                do {
                    try await clock.sleep(until: began.advanced(by: step.offset))
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                show(step.frame)
            }
        }
    }

    /// Ends a lift early without touching the image: the caller is about to set the image for a new state. True when a
    /// lift was running.
    @discardableResult
    func cancel() -> Bool {
        task?.cancel()
        task = nil
        return lift.cancel()
    }

    private func show(_ frame: MenuBarLidLift.Frame) {
        guard let name = StatusItemGlyph.captureName(for: frame) else {
            lift.finish()
            task = nil
            restore()
            return
        }
        if images[name] == nil {
            images[name] = StatusItemGlyph.image(named: name, fallbackSymbol: "doc.on.clipboard", description: "Pesto")
        }
        button()?.image = images[name]
    }

    private func reduceMotionMayHaveChanged() {
        if Motion.reduceMotion, cancel() { restore() }
    }
}
