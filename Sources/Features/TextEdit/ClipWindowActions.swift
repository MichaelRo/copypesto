// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The setters of the Clip window's ••• menu and of its expiry and privacy chips (ADR 0118), on the paths the card
/// menu uses: the expiry through `ClipEditor`, Mark as Sensitive through `ClipEditor.setSensitive`, and Treat as Secret
/// and Not a Secret through `AppState`, which asks for Touch ID where the shelf does (ADRs 0003, 0090, 0093).
@MainActor
struct ClipWindowActions {
    let item: ClipboardItem
    let editor: ClipEditor
    let appState: AppState
    let nsfwMode: NSFWMode

    var menuItems: [PopUpMenuItem] {
        var items: [PopUpMenuItem] = [
            .submenu(String(localized: "Set Expiry"), Self.expiryItems(item: item, set: setExpiry))
        ]
        let privacy = sensitiveItems + secretItems
        if !privacy.isEmpty { items += [.divider] + privacy }
        return items
    }

    static func expiryItems(item: ClipboardItem, set: @escaping (Date?) -> Void) -> [PopUpMenuItem] {
        var items: [PopUpMenuItem] = [
            .choice(String(localized: "Burn After Paste"), isOn: item.expiresAt == .distantPast) { set(.distantPast) },
            .action(String(localized: "Expire in 1 Hour")) { set(.now + 3600) },
            .action(String(localized: "Expire in 24 Hours")) { set(.now + 86_400) },
            .action(String(localized: "Expire in 1 Week")) { set(.now + 7 * 86_400) }
        ]
        if item.expiresAt != nil {
            items += [.divider, .action(String(localized: "Remove Expiry")) { set(nil) }]
        }
        return items
    }

    /// Mark as Sensitive, or Mark as Not Sensitive on a clip that is; nothing where the shelf offers neither.
    var sensitiveItems: [PopUpMenuItem] {
        let plan = ShelfBulk.sensitivityPlan(
            [ShelfBulk.SensitivityCandidate(
                id: item.id, type: item.type, isNSFW: item.isCoveredByContentFilter(in: nsfwMode),
                isHiddenSecret: item.sensitivityRaw != nil, isCovered: false, isConcealed: false
            )],
            platform: .mac
        )
        guard !plan.targets.isEmpty else { return [] }
        let title = plan.makeSensitive
            ? String(localized: "Mark as Sensitive") : String(localized: "Mark as Not Sensitive")
        return [.action(title) { setSensitive(plan.makeSensitive) }]
    }

    /// Treat as Secret on a plain text, Not a Secret on one the scan's heuristics or the person hid.
    var secretItems: [PopUpMenuItem] {
        let id = item.id
        let appState = appState
        switch SecretChoice.offered(for: item) {
        case .treatAsSecret:
            return [.action(String(localized: "Treat as Secret")) { appState.treatAsSecret(id) }]
        case .notASecret:
            return [.action(String(localized: "Not a Secret")) { appState.showAsNotSecret(id) }]
        case nil:
            return []
        }
    }

    private var canSave: Bool {
        !item.isDeleted && item.modelContext != nil && !appState.isHistoryLockedNow()
    }

    func setExpiry(_ date: Date?) {
        guard canSave else { return }
        editor.edit(item, refreshesRow: false, changesFilter: false) { $0.expiresAt = date }
    }

    private func setSensitive(_ sensitive: Bool) {
        guard canSave else { return }
        editor.setSensitive([item], to: sensitive)
    }
}
