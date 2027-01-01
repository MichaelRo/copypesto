// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The setters of the Clip window's ••• menu and of its expiry and privacy chips (ADR 0016), on the paths the card
/// menu uses: the expiry through `ClipEditor`, Mark as Sensitive through `ClipEditor.setSensitive`, and Treat as Secret
/// and Not a Secret through `AppState`, which asks for Touch ID where the shelf does (ADR 0003).
@MainActor
struct ClipWindowActions {
    let item: ClipboardItem
    let editor: ClipEditor
    let appState: AppState
    let nsfwMode: NSFWMode
    /// Shows a refusal in the window, where the person is looking, rather than on the shelf.
    var report: (String) -> Void = { _ in }

    /// The ••• menu sets what has no chip yet; the way back is on the chip that appears (ADR 0016).
    var menuItems: [PopUpMenuItem] {
        var items: [PopUpMenuItem] = []
        if item.pinnedHotkeyIndex == nil {
            items.append(.submenu(String(localized: "Paste Shortcut"), shortcutItems))
        }
        if item.expiresAt == nil {
            items.append(.submenu(String(localized: "Set Expiry"), Self.expiryItems(item: item, set: setExpiry)))
        }
        var privacy: [PopUpMenuItem] = []
        if !isSensitive { privacy += sensitiveItems }
        if item.sensitivityRaw == nil { privacy += secretItems }
        if !privacy.isEmpty { items += (items.isEmpty ? [] : [.divider]) + privacy }
        return items
    }

    /// What the Sensitive chip and the menu both go by, so a chip never offers Mark as Sensitive.
    var isSensitive: Bool {
        item.isCoveredByContentFilter(in: nsfwMode)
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

    /// The paste shortcut's menu: ⌃1 to ⌃9 less the ones the system holds, and Remove Shortcut while one is set.
    var shortcutItems: [PopUpMenuItem] {
        Self.shortcutItems(
            current: item.pinnedHotkeyIndex, unavailable: appState.hotkeyController.unavailableSlots,
            assign: assignShortcut
        )
    }

    static func shortcutItems(
        current: Int?, unavailable: Set<Int>, assign: @escaping (Int?) -> Void
    )
    -> [PopUpMenuItem] {
        var items: [PopUpMenuItem] = (1...9).filter { !unavailable.contains($0) }.map { slot in
            .choice("\u{2303}\(slot)", isOn: current == slot) { if current != slot { assign(slot) } }
        }
        if current != nil {
            items += [.divider, .action(String(localized: "Remove Shortcut")) { assign(nil) }]
        }
        return items
    }

    /// Mark as Sensitive, or Mark as Not Sensitive on a clip that is; nothing where the shelf offers neither.
    var sensitiveItems: [PopUpMenuItem] {
        let covered = appState.isContentCovered(
            screenSharingPrivacy: AppDefaults.store.value(for: Setting.screenSharingPrivacy)
        )
        let plan = ShelfBulk.sensitivityPlan(
            [ShelfBulk.SensitivityCandidate(
                id: item.id, type: item.type, isNSFW: isSensitive,
                isHiddenSecret: item.sensitivityRaw != nil, isCovered: covered, isConcealed: false,
                isPending: item.analysisPending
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
        let report = report
        switch SecretChoice.offered(for: item) {
        case .treatAsSecret:
            return [.action(String(localized: "Treat as Secret")) { appState.treatAsSecret(id) }]
        case .notASecret:
            return [.action(String(localized: "Not a Secret")) {
                Task { if let refusal = await appState.showAsNotSecret(id, surface: .clipWindow) { report(refusal) } }
            }]
        case nil:
            return []
        }
    }

    private var canSave: Bool {
        !item.isDeleted && item.modelContext != nil && !appState.isHistoryLockedNow()
    }

    /// Through the card menu's path: one Undo, and a slot another clip held moves here (ADR 0016).
    func assignShortcut(_ slot: Int?) {
        guard canSave else { return }
        let id = item.id
        let appState = appState
        Task {
            await appState.attempt("Couldn\u{2019}t save the shortcut") {
                _ = try await appState.unlockedStorage?.assignHotkeySlot(slot, to: id)
            }
        }
    }

    func setExpiry(_ date: Date?) {
        guard canSave else { return }
        editor.edit(item, refreshesRow: false, changesFilter: false) { $0.expiresAt = date }
    }

    private func setSensitive(_ sensitive: Bool) {
        let covered = appState.isContentCovered(
            screenSharingPrivacy: AppDefaults.store.value(for: Setting.screenSharingPrivacy)
        )
        guard canSave, !covered, !item.analysisPending else { return }
        editor.setSensitive([item], to: sensitive)
    }
}
