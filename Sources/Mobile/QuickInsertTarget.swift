// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// Where the app keeps the AutoFill set and its key, and whether the person wants one (ADR 0051). A hosted test names
/// its own folder and key storage; a UI-test launch keeps the key in memory and the file in its own folder.
@MainActor
struct QuickInsertTarget {
    let file: QuickInsertFile
    let keys: QuickInsertKeyStore
    let isEnabled: @MainActor () -> Bool

    /// The keyboard's own clips beside the set (ADR 0104), which the app only ever removes.
    var additions: KeyboardAdditionsFile {
        KeyboardAdditionsFile(root: file.root)
    }

    var gifs: QuickInsertGIFStore {
        QuickInsertGIFStore(root: file.root)
    }

    var thumbs: QuickInsertThumbStore {
        QuickInsertThumbStore(root: file.root)
    }

    /// The collections and the after-insert choice the person made for the keyboard (ADR 0062).
    var options: @MainActor () -> QuickInsertSelection.Options = { QuickInsertTarget.options(from: AppDefaults.store) }

    static func options(from defaults: UserDefaults) -> QuickInsertSelection.Options {
        QuickInsertSelection.Options(
            storedCollections: defaults.value(for: Setting.keyboardCollections),
            hiddenCollectionIDs: HiddenCollections.ids(from: defaults.value(for: Setting.hiddenMobileCollections)),
            lockedCollectionIDs: LockedCollections.current(from: defaults),
            returnsAfterInsert: defaults.value(for: Setting.keyboardReturnsAfterInsert),
            keyboardSize: KeyboardSize(rawValue: defaults.value(for: Setting.keyboardSize)) ?? .system,
            accent: MobileAppState.widgetTheme(from: defaults),
            keyboardEnabled: defaults.value(for: Setting.keyboardEnabled),
            autoFillEnabled: defaults.value(for: Setting.autoFillEnabled),
            rememberFillIns: defaults.value(for: Setting.rememberFillIns),
            capture: KeyboardCaptureSettings(
                mode: KeyboardCaptureMode(stored: defaults.value(for: Setting.keyboardCapture)),
                keepsRemoteCopies: defaults.value(for: Setting.keepsRemoteCopies)
            ),
            asksWithModel: defaults.value(for: Setting.appleIntelligenceEnabled)
        )
    }

    private static let uiTestSecrets = InMemorySecretStore()

    static var current: QuickInsertTarget? {
        let mode = LaunchMode.current
        guard mode != .hostedTests, let file = QuickInsertFile.current else { return nil }
        let secrets: any SecretStoring = mode == .uiTest
            ? uiTestSecrets
            : SharedKeychainSecretStore(accessGroup: AppIdentity.quickInsertKeychainGroup(in: .main))
        return QuickInsertTarget(
            file: file, keys: QuickInsertKeyStore(secrets: secrets),
            isEnabled: {
                let store = AppDefaults.store
                return store.value(for: Setting.keyboardEnabled)
                    || store.value(for: Setting.autoFillEnabled)
                    || (store.object(forKey: Setting.keyboardEnabled.name) == nil
                        && store.object(forKey: Setting.autoFillEnabled.name) == nil
                        && store.value(for: Setting.quickInsertEnabled))
            }
        )
    }
}
