// SPDX-License-Identifier: MIT
import AppKit

/// Owns action closures, lifecycle delegate hooks, and any async menu tasks (e.g. on-demand barcode detection) for
/// one open native card context menu. Retained via an associated object on the `NSMenu` until the menu is deallocated;
/// closures are cleared right after `menuDidClose(_:)` so captured clip references drop immediately.
@MainActor
final class CardMenuSession: NSObject, NSMenuDelegate {
    private static var associatedKey: UInt8 = 0

    private var actions: [() -> Void] = []
    private var openHooks: [() -> Void] = []
    private var asyncTasks: [Task<Void, Never>] = []
    var isTracking = false

    func attach(to menu: NSMenu) {
        menu.delegate = self
        objc_setAssociatedObject(menu, &Self.associatedKey, self, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    func item(
        title: String,
        symbol: String? = nil,
        image: NSImage? = nil,
        keyEquivalent: String = "",
        modifiers: NSEvent.ModifierFlags = [],
        isAlternate: Bool = false,
        state: NSControl.StateValue = .off,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    )
    -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: #selector(fire(_:)), keyEquivalent: keyEquivalent)
        menuItem.target = self
        menuItem.keyEquivalentModifierMask = modifiers
        menuItem.isAlternate = isAlternate
        menuItem.state = state
        menuItem.isEnabled = isEnabled
        menuItem.image = image ?? symbol.flatMap(Self.symbolImage)
        actions.append(action)
        menuItem.tag = actions.count - 1
        return menuItem
    }

    func submenuItem(
        title: String,
        symbol: String? = nil,
        submenu: NSMenu,
        isEnabled: Bool = true
    )
    -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        menuItem.submenu = submenu
        menuItem.isEnabled = isEnabled
        menuItem.image = symbol.flatMap(Self.symbolImage)
        return menuItem
    }

    func onWillOpen(_ hook: @escaping () -> Void) {
        openHooks.append(hook)
    }

    func track(_ task: Task<Void, Never>) {
        asyncTasks.append(task)
    }

    static func symbolImage(_ name: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
    }

    @objc
    private func fire(_ sender: NSMenuItem) {
        guard actions.indices.contains(sender.tag) else { return }
        actions[sender.tag]()
    }

    func menuWillOpen(_: NSMenu) {
        isTracking = true
        let hooks = openHooks
        openHooks.removeAll()
        for hook in hooks {
            hook()
        }
    }

    func menuDidClose(_: NSMenu) {
        isTracking = false
        openHooks.removeAll()
        for task in asyncTasks {
            task.cancel()
        }
        asyncTasks.removeAll()
        // Defer clearing actions by one turn so AppKit's synchronous `fire(_:)` completes first, then drop every
        // closure capturing `ClipboardCard` / `ClipboardItem` / `revealedSecret` immediately.
        Task { @MainActor [weak self] in
            guard let self, !self.isTracking else { return }
            self.actions.removeAll()
        }
    }
}
