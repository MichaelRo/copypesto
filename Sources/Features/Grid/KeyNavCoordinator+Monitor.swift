// SPDX-License-Identifier: MIT
import AppKit

extension KeyNavCoordinator {
    func start() {
        guard monitor == nil else { return }
        let center = NotificationCenter.default
        // Synchronous (`queue: nil`): `NSMenu.popUp` defers `OperationQueue.main` during tracking.
        menuObservers = [
            center.addObserver(
                forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
            ) { [weak self] note in
                // AppKit always posts NSMenu tracking notifications synchronously on the main thread.
                nonisolated(unsafe) let menu = note.object as? NSMenu
                MainActor.assumeIsolated { self?.noteMenuBegan(menu) }
            },
            center.addObserver(
                forName: NSMenu.didEndTrackingNotification, object: nil, queue: nil
            ) { [weak self] note in
                // Same invariant as above: AppKit posts the end of menu tracking synchronously on the main thread.
                nonisolated(unsafe) let menu = note.object as? NSMenu
                MainActor.assumeIsolated { self?.noteMenuEnded(menu) }
            }
        ]
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
    }

    private func noteMenuBegan(_ menu: NSMenu?) {
        activeMenus.removeAll { $0.menu == nil }
        guard let menu, !activeMenus.contains(where: { $0.menu === menu }) else { return }
        activeMenus.append(WeakMenu(menu: menu))
    }

    private func noteMenuEnded(_ menu: NSMenu?) {
        guard let menu else {
            activeMenus.removeAll()
            return
        }
        // A submenu still open under the menu that ended is closed with it, whether or not AppKit posts its own end.
        activeMenus.removeAll { entry in
            guard let open = entry.menu else { return true }
            var current: NSMenu? = open
            while let candidate = current {
                if candidate === menu { return true }
                current = candidate.supermenu
            }
            return false
        }
    }

    func stop() {
        menuObservers.forEach(NotificationCenter.default.removeObserver)
        menuObservers.removeAll()
        activeMenus.removeAll()
        guard let obs = monitor else { return }
        NSEvent.removeMonitor(obs)
        monitor = nil
    }
}
