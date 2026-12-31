// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

extension ClipCard {
    var tapRoute: CardTap {
        CardTap.route(
            appearance.tapAction, isSelecting: library.isSelecting, type: item.type,
            isSecret: item.sensitivityRaw != nil, isConcealed: concealment.isConcealed
        )
    }

    var showsCopyButton: Bool {
        appearance.tapAction.showsCopyButton(isSelecting: library.isSelecting, type: item.type)
    }

    func tap() {
        let route = tapRoute
        switch route {
        case .toggleSelection:
            library.toggleSelection(item.id)
        case .copy:
            copy()
        case .preview, .details:
            guard appState.canCopy(item) else { return }
            if route == .preview { library.previewFromCard(item.id) } else { library.open(item.id) }
        }
    }
}
