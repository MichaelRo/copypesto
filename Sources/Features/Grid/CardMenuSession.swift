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
    private var lazySubmenus: [ObjectIdentifier: (NSMenu) -> Void] = [:]
    private var asyncTasks: [Task<Void, Never>] = []
    var isTracking = false

    func attach(to menu: NSMenu) {
        menu.delegate = self
        objc_setAssociatedObject(menu, &Self.associatedKey, self, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    /// Registers a submenu whose rows are populated lazily on first `menuNeedsUpdate(_:)` (hover/open) so opening the
    /// root context menu stays O(1) even on megabyte clips.
    func registerLazySubmenu(_ submenu: NSMenu, populate: @escaping (NSMenu) -> Void) {
        submenu.delegate = self
        lazySubmenus[ObjectIdentifier(submenu)] = populate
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

    private static let symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
    private static var symbolCache: [String: NSImage] = [:]
    private static var emojiCache: [String: NSImage] = [:]

    static func symbolImage(_ name: String) -> NSImage? {
        if let cached = symbolCache[name] { return cached }
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(symbolConfiguration) else { return nil }
        if symbolCache.count >= 128 { symbolCache.removeAll(keepingCapacity: true) }
        symbolCache[name] = image
        return image
    }

    static func cachedEmojiImage(_ emoji: String) -> NSImage {
        if let cached = emojiCache[emoji] { return cached }
        let image = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12)]
            let text = NSAttributedString(string: emoji, attributes: attributes)
            let size = text.size()
            let origin = NSPoint(x: (rect.width - size.width) / 2, y: (rect.height - size.height) / 2)
            text.draw(at: origin)
            return true
        }
        image.isTemplate = false
        if emojiCache.count >= 64 { emojiCache.removeAll(keepingCapacity: true) }
        emojiCache[emoji] = image
        return image
    }

    @objc
    private func fire(_ sender: NSMenuItem) {
        guard actions.indices.contains(sender.tag) else { return }
        actions[sender.tag]()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let key = ObjectIdentifier(menu)
        guard let populate = lazySubmenus.removeValue(forKey: key) else { return }
        populate(menu)
    }

    func menuWillOpen(_: NSMenu) {
        isTracking = true
        let hooks = openHooks
        openHooks.removeAll()
        for hook in hooks {
            hook()
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        // Submenu closure must not tear down the root menu's tracking state or deferred actions.
        guard objc_getAssociatedObject(menu, &Self.associatedKey) as AnyObject? === self else { return }
        isTracking = false
        openHooks.removeAll()
        lazySubmenus.removeAll()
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
