// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// Where the app keeps the AutoFill set and its key, and whether the person wants one (ADR 0022). A hosted test names
/// its own folder and key storage; a UI-test launch keeps the key in memory and the file in its own folder.
@MainActor
struct QuickInsertTarget {
    let file: QuickInsertFile
    let keys: QuickInsertKeyStore
    let isEnabled: @MainActor () -> Bool

    /// Only the keyboard copies whole pictures, so without it in use there are none (ADR 0022).
    var isKeyboardAdded: @MainActor () -> Bool = { PestoKeyboardPresence.isAdded }

    /// The keyboard's own clips beside the set (ADR 0022), which the app only ever removes.
    var additions: KeyboardAdditionsFile {
        KeyboardAdditionsFile(root: file.root)
    }

    var gifs: QuickInsertGIFStore {
        QuickInsertGIFStore(root: file.root)
    }

    var thumbs: QuickInsertThumbStore {
        QuickInsertThumbStore(root: file.root)
    }

    var pictures: QuickInsertPictureStore {
        QuickInsertPictureStore(root: file.root)
    }

    /// Every picture beside the set, in whatever size: they leave together, wherever the set is emptied.
    func removeSidecars() {
        thumbs.removeAll()
        gifs.removeAll()
        pictures.removeAll()
    }

    func removeSidecars(id: UUID) {
        thumbs.remove(id: id)
        gifs.remove(id: id)
        pictures.remove(id: id)
    }

    /// The collections and the after-insert choice the person made for the keyboard (ADR 0022).
    var options: @MainActor () -> QuickInsertSelection.Options = { QuickInsertTarget.options(from: AppDefaults.store) }

    static func options(from defaults: UserDefaults) -> QuickInsertSelection.Options {
        QuickInsertSelection.Options(
            storedCollections: defaults.value(for: Setting.keyboardCollections),
            hiddenCollectionIDs: HiddenCollections.ids(from: defaults.value(for: Setting.hiddenMobileCollections)),
            lockedCollectionIDs: LockedCollections.current(from: defaults),
            returnsAfterInsert: !usesRealKeyboard && defaults.value(for: Setting.keyboardReturnsAfterInsert),
            keyboardSize: KeyboardSize(rawValue: defaults.value(for: Setting.keyboardSize)) ?? .system,
            accent: WidgetSnapshot.Theme.current(in: defaults),
            keyboardEnabled: defaults.value(for: Setting.keyboardEnabled),
            autoFillEnabled: defaults.value(for: Setting.autoFillEnabled),
            rememberFillIns: defaults.value(for: Setting.rememberFillIns),
            capture: KeyboardCaptureSettings(
                mode: KeyboardCaptureMode(stored: defaults.value(for: Setting.keyboardCapture)),
                keepsRemoteCopies: defaults.value(for: Setting.keepsRemoteCopies)
            ),
            asksWithModel: defaults.value(for: Setting.appleIntelligenceEnabled),
            hidesWhileCaptured: defaults.value(for: Setting.screenSharingPrivacy)
        )
    }

    // Captures for the App Store and the website hand their clips to the Simulator's own keyboard and widgets.
    #if DEBUG
    static let usesRealKeyboard = LaunchMode.current == .uiTest
        && ProcessInfo.processInfo.environment["PESTO_UITEST_REAL_KEYBOARD"] == "1"
    #else
    static let usesRealKeyboard = false
    #endif
    private static let uiTestSecrets = InMemorySecretStore()

    static var current: QuickInsertTarget? {
        let mode = LaunchMode.current
        let shared = usesRealKeyboard
            ? FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppIdentity.appGroupID)
            .map(QuickInsertFile.init(root:))
            : QuickInsertFile.current
        guard mode != .hostedTests, let file = shared else { return nil }
        let secrets: any SecretStoring = mode == .uiTest && !usesRealKeyboard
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
