// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

extension ClipCard {
    var tapRoute: CardTap {
        CardTap.route(appearance.tapAction, isSelecting: library.isSelecting)
    }

    var showsCopyButton: Bool {
        appearance.tapAction.showsCopyButton(isSelecting: library.isSelecting, type: item.type)
    }

    func tap() {
        switch tapRoute {
        case .toggleSelection:
            library.toggleSelection(item.id)
        case .copy:
            copy()
        case .details:
            guard appState.canCopy(item) else { return }
            library.open(item.id)
        }
    }
}
