// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// The foot of the detail's card: where the clip came from, when it was copied and how long it is, the one place the
/// detail states its facts. The collection is left to its chip below the card.
enum ClipDetailFoot {
    @MainActor
    static func text(
        for item: ClipboardItem,
        isShown: Bool,
        peerDeviceNames: [String: String] = [:],
        sourceApp: SyncAppCatalog.Entry? = nil,
        locale: Locale = .current
    )
    -> String {
        ClipFacts.line(
            for: item, collectionName: nil, isShown: isShown,
            peerDeviceNames: peerDeviceNames, sourceApp: sourceApp, locale: locale
        )
    }
}
