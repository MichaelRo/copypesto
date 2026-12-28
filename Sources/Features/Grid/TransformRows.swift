// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

@MainActor
struct TransformRows {
    static let flatLimit = 8

    let transforms: [TextTransform]
    let perform: (TextTransform) -> Void

    func append(to menu: NSMenu, via session: CardMenuSession) {
        guard !transforms.isEmpty else { return }
        if transforms.count <= Self.flatLimit {
            appendFlat(transforms, to: menu, via: session)
            return
        }
        let sections = TextTransform.grouped(transforms)
        let primary = sections.filter { !$0.group.isSubmenu }
        let submenus = sections.filter(\.group.isSubmenu)
        for section in primary {
            appendFlat(section.transforms, to: menu, via: session)
        }
        if !primary.isEmpty, !submenus.isEmpty {
            menu.addItem(.separator())
        }
        for section in submenus {
            let sub = NSMenu(title: section.group.title)
            sub.autoenablesItems = false
            appendFlat(section.transforms, to: sub, via: session)
            menu.addItem(session.submenuItem(title: section.group.title, submenu: sub))
        }
    }

    private func appendFlat(_ list: [TextTransform], to menu: NSMenu, via session: CardMenuSession) {
        for transform in list {
            menu.addItem(session.item(title: transform.rawValue, symbol: transform.symbolName) {
                perform(transform)
            })
        }
    }
}
