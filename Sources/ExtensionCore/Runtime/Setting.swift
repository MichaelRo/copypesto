// SPDX-License-Identifier: MIT
import Foundation

/// Every preference and every piece of small state Pesto keeps in `UserDefaults`, with its default. A key is named
/// here once: `@AppStorage(Setting.cardSize)` in a view, `AppDefaults.store.value(for: Setting.cardSize)` anywhere
/// else. `SettingKeyTests` fails on a duplicate name, and `SettingsRegistryTests` on a raw key in the sources.
///
/// Keys that belong to one policy type and travel with its own typed store (`PrivacyStats`, `ExclusionAllowances`)
/// stay with that type; the ones its Settings pane binds are listed here by name.
public enum Setting {
    // MARK: Appearance

    public static let appearanceMode = SettingKey("appearanceMode", default: "system")
    public static let accentColorHex = SettingKey("accentColorHex", default: AccentChoice.defaultStored)
    public static let appTheme = SettingKey("appTheme", default: AppTheme.basil.rawValue)
    /// The theme for dark appearance; empty means the same one as `appTheme`.
    public static let appThemeDark = SettingKey("appThemeDark", default: "")
    public static let appIcon = SettingKey("appIcon", default: AppIconChoice.basil.rawValue)
    /// The app icon follows the theme (`AppIconMatching`): on for the Mac, off for iPhone and iPad (ADR 0013).
    public static let matchesAppIcon = SettingKey("matchesAppIcon", default: AppIconMatching.isOnByDefault)
    public static let cardSize = SettingKey("cardSize", default: "large")
    public static let cardWidth = SettingKey("cardWidth", default: 0)
    public static let shelfPosition = SettingKey("shelfPosition", default: ShelfPosition.bottom.rawValue)
    public static let shelfSurface = SettingKey("shelfSurface", default: ShelfSurface.solid.rawValue)

    // MARK: History

    public static let retentionDays = SettingKey("retentionDays", default: 30)
    public static let retentionMaxItems = SettingKey("retentionMaxItems", default: 5000)
    public static let clearOnScreenLock = SettingKey("clearOnScreenLock", default: false)
    public static let clearOnQuit = SettingKey("clearOnQuit", default: false)

    // MARK: Capture

    public static let ruleStripTracking = SettingKey("ruleStripTracking", default: true)
    public static let ruleTrimWhitespace = SettingKey("ruleTrimWhitespace", default: false)
    public static let ruleNormalizeLineEndings = SettingKey("ruleNormalizeLineEndings", default: true)
    public static let ruleRemoveDuplicateSpaces = SettingKey("ruleRemoveDuplicateSpaces", default: false)
    public static let doubleCopyAppend = SettingKey("doubleCopyAppendEnabled", default: false)
    public static let additionalExcludedBundleIDs = SettingKey("additionalExcludedBundleIDs", default: "")

    // MARK: Privacy

    public static let skipSensitiveMedia = SettingKey("skipSensitiveMedia", default: false)
    public static let nsfwMode = SettingKey("nsfwMode", default: "blur")
    /// Pesto learns from Mark as Sensitive, Treat as Secret and Not a Secret on this device (ADR 0003).
    public static let learnsFromChoices = SettingKey("learnsFromSensitivityChoices", default: true)
    /// Universal Clipboard copies. Off on a Mac until its welcome turns it on; on for iPhone and iPad, which kept a
    /// Mac's copy before the setting reached them (ADR 0022).
    public static let keepsRemoteCopies = SettingKey("keepsRemoteCopies", default: remoteCopiesKeptByDefault)
    #if os(iOS)
    private static let remoteCopiesKeptByDefault = true
    #else
    private static let remoteCopiesKeptByDefault = false
    #endif
    /// Sync (ADR 0017): off until the person turns it on, per Mac, and never carried by the settings backup or export.
    public static let syncEnabled = SettingKey("syncEnabled", default: false)
    public static let syncIncludesSecrets = SettingKey("syncIncludesSecrets", default: false)
    public static let syncFolderPath = SettingKey("syncFolderPath", default: "")
    /// The folder an iPhone or iPad was given in the file picker, as a security-scoped bookmark in base64.
    public static let syncFolderBookmark = SettingKey("syncFolderBookmark", default: "")
    public static let syncDeviceSerial = SettingKey("syncDeviceSerial", default: 0)
    /// iOS: read the clipboard and add what is new when Pesto opens. Off, what is new is offered with the Paste button,
    /// and the clipboard's content is never read.
    public static let addsCopiesOnOpen = SettingKey("addsCopiesOnOpen", default: false)
    /// What a tap on a card does on iPhone and iPad (`CardTapAction`).
    public static let cardTapAction = SettingKey("cardTapAction", default: CardTapAction.copy.rawValue)
    /// iOS: the last observed outcome of automatic capture ("working:<epoch>" or "blocked:<epoch>", never content).
    public static let automaticCaptureStatus = SettingKey("automaticCaptureStatus", default: "")
    /// iOS: the clipboard's change count last offered, added or written by Pesto, so one copy is offered once.
    public static let lastSeenPasteboardChange = SettingKey("lastSeenPasteboardChange", default: -1)
    /// iOS: the clipboard's change count already consumed (copied from Pesto, pasted, or auto-added) so the toolbar
    /// PasteButton stays hidden across cold restarts until a fresh external copy increments `changeCount`.
    public static let lastConsumedPasteboardChange = SettingKey("lastConsumedPasteboardChange", default: -1)
    /// iOS: keep a small sealed set of pinned and recent text ready for AutoFill's text insertion (ADR 0022).
    public static let quickInsertEnabled = SettingKey("quickInsertEnabled", default: true)
    public static let keyboardEnabled = SettingKey("keyboardEnabled", default: true)
    public static let autoFillEnabled = SettingKey("autoFillEnabled", default: true)
    public static let widgetsEnabled = SettingKey("widgetsEnabled", default: true)
    /// Off by default (ADRs 0003, 0020): with the History Lock on, widgets, AutoFill and the keyboard
    /// are
    /// empty unless the person turns this on.
    public static let showsClipsOutsideWhileLocked = SettingKey("showsClipsOutsideWhileLocked", default: false)
    /// iOS: the collections the keyboard and AutoFill carry, in the person's order, as comma-separated ids or `*` for
    /// all eligible collections (ADR 0022).
    public static let keyboardCollections = SettingKey(
        "keyboardCollections",
        default: QuickInsertPolicy.allCollectionsToken
    )
    /// iOS: optional manual collection UUID where clipboard pastes land by default; empty means All Clips.
    public static let defaultPasteCollectionID = SettingKey("defaultPasteCollectionID", default: "")
    /// iOS: collections hidden from the iPhone chip bar on this device only, as comma-separated UUID strings.
    public static let hiddenMobileCollections = SettingKey("hiddenMobileCollections", default: "")
    /// Collections locked on this device (ADR 0003), as comma-separated UUID strings: their clips show only inside
    /// the collection, after Touch ID, Face ID or the password, and never leave Pesto.
    public static let lockedCollections = SettingKey("lockedCollections", default: "")
    /// iOS: after a tap inserts a clip, the keyboard moves to the person's own keyboard (ADR 0022).
    public static let keyboardReturnsAfterInsert = SettingKey("keyboardReturnsAfterInsert", default: true)
    /// iOS: what the keyboard does with a copy made while it is open (`KeyboardCaptureMode`, ADR 0022).
    public static let keyboardCapture = SettingKey("keyboardCapture", default: "off")
    /// iOS: how tall the keyboard is (Small, System, Large; ADR 0022).
    public static let keyboardSize = SettingKey("keyboardSize", default: KeyboardSize.system.rawValue)
    /// In the widget extension's own preferences: the clip a tile last copied in place and when, as
    /// `<UUID>@<seconds since 1970>`, so that tile shows Copied for a moment (ADR 0023). Never any content.
    public static let widgetLastCopy = SettingKey("widgetLastCopy", default: "")
    /// In the widget extension's own preferences: the page each medium or large widget shows (`WidgetPaging.Pages`
    /// as JSON). Never any content; the app never reads it (ADR 0023).
    public static let widgetPages = SettingKey("widgetPages", default: "")
    public static let deviceID = SettingKey("deviceID", default: "")
    public static let opensQuickMenuAtCursor = SettingKey("opensQuickMenuAtCursor", default: false)
    public static let screenSharingPrivacy = SettingKey("screenSharingPrivacy", default: false)
    public static let stripMetadataOnDragOut = SettingKey("stripMetadataOnDragOut", default: false)
    public static let biometricLockEnabled = SettingKey("biometricLockEnabled", default: false)
    public static let biometricLockTimeoutMinutes = SettingKey(
        "biometricLockTimeoutMinutes", default: 5
    )
    /// When the History Lock was last switched on; an unlock from before it does not count (`HistoryLockPolicy`).
    public static let historyLockSwitchedOnAt = SettingKey("historyLockSwitchedOnAt", default: Date.distantPast)
    /// When the person last saved a backup from the iPhone or iPad by hand (ADR 0010); distant past until then.
    public static let lastManualBackup = SettingKey("lastManualBackup", default: Date.distantPast)
    /// iOS: when the newest backup restored here was made, so a device just filled from it is not told to back up.
    public static let lastRestoredBackup = SettingKey("lastRestoredBackup", default: Date.distantPast)
    public static let authenticationGraceMinutes = SettingKey(
        "authenticationGraceMinutes", default: 5
    )
    public static let linkPreviews = SettingKey(LinkPreviewPolicy.defaultsKey, default: false)
    public static let appleIntelligenceEnabled = SettingKey("appleIntelligenceEnabled", default: true)

    // MARK: Automatic backup (per Mac, never exported; read through AutoBackupSettings)

    public static let autoBackupEnabled = SettingKey("autoBackupEnabled", default: false)
    /// The chosen folder's path; absent until one is chosen.
    public static let autoBackupFolder = SettingKey("autoBackupFolder", default: "")
    /// The header of the last backup written, which later ones reuse so no passphrase is asked for again.
    public static let autoBackupHeader = SettingKey("autoBackupHeader", default: Data())
    public static let autoBackupLastDate = SettingKey("autoBackupLastDate", default: Date.distantPast)
    public static let autoBackupLastBytes = SettingKey("autoBackupLastBytes", default: 0)
    public static let autoBackupIncludesSecrets = SettingKey("autoBackupIncludesSecrets", default: false)
    public static let autoBackupSkippedLarge = SettingKey("autoBackupSkippedLarge", default: 0)
    public static let autoBackupLastClipCount = SettingKey("autoBackupLastClipCount", default: 0)
    public static let autoBackupPausedAfterClear = SettingKey("autoBackupPausedAfterClear", default: false)
    public static let autoBackupDeleteFailed = SettingKey("autoBackupDeleteFailed", default: false)
    public static let autoBackupRunsAutomatically = SettingKey("autoBackupRunsAutomatically", default: true)
    public static let autoBackupProtection = SettingKey("autoBackupProtection", default: "")
    public static let autoBackupProblem = SettingKey("autoBackupProblem", default: "")

    // MARK: General

    public static let pinnedWindowAutoPaste = SettingKey("pinnedWindowAutoPaste", default: true)
    /// The key pressed after each clip of a paste stack, a `StackAdvanceKey` raw value (ADR 0009).
    public static let stackAdvanceKey = SettingKey("stackAdvanceKey", default: "none")
    public static let pictureSaveFolder = SettingKey("pictureSaveFolder", default: "")
    public static let soundEffects = SettingKey(SoundEffectPolicy.defaultsKey, default: false)
    public static let searchHistory = SettingKey("searchHistory", default: "")
    public static let hasOnboarded = SettingKey("hasOnboarded", default: false)
    public static let showMenuBarIcon = SettingKey("showMenuBarIcon", default: true)
    public static let shelfSuggestionsEnabled = SettingKey("shelfSuggestionsEnabled", default: true)
    public static let pinnedAppChipBundleIDs = SettingKey("pinnedAppChipBundleIDs", default: "")
    public static let rememberFillIns = SettingKey("rememberFillIns", default: true)

    // MARK: Shortcuts (key code and modifier mask; a zero mask means the default, or none for the optional ones)

    public static let overlayHotkeyKeyCode = SettingKey("overlayHotkeyKeyCode", default: 0)
    public static let overlayHotkeyModifiers = SettingKey("overlayHotkeyModifiers", default: 0)
    public static let quickPasteHotkeyKeyCode = SettingKey("quickPasteHotkeyKeyCode", default: 0)
    public static let quickPasteHotkeyModifiers = SettingKey("quickPasteHotkeyModifiers", default: 0)
    public static let pastePlainHotkeyKeyCode = SettingKey("pastePlainHotkeyKeyCode", default: 0)
    public static let pastePlainHotkeyModifiers = SettingKey("pastePlainHotkeyModifiers", default: 0)
    public static let togglePinnedWindowHotkeyKeyCode = SettingKey("togglePinnedWindowHotkeyKeyCode", default: 0)
    public static let togglePinnedWindowHotkeyModifiers = SettingKey("togglePinnedWindowHotkeyModifiers", default: 0)
    public static let toggleCaptureHotkeyKeyCode = SettingKey("toggleCaptureHotkeyKeyCode", default: 0)
    public static let toggleCaptureHotkeyModifiers = SettingKey("toggleCaptureHotkeyModifiers", default: 0)
    public static let toggleClipContentsHotkeyKeyCode = SettingKey("toggleClipContentsHotkeyKeyCode", default: 0)
    public static let toggleClipContentsHotkeyModifiers = SettingKey("toggleClipContentsHotkeyModifiers", default: 0)

    // MARK: State this Mac keeps about itself (never exported)

    public static let settingsWindowFrame = SettingKey("settingsWindowFrame", default: "")
    /// The person chose Not Now in the welcome, so an update does not ask for Accessibility again.
    public static let declinedAutoPaste = SettingKey("declinedAutoPaste", default: false)
    /// macOS allowed Pesto to paste on this Mac at least once.
    public static let hadAccessibility = SettingKey("hadAccessibility", default: false)
    /// The pane Settings was last on, so it opens there again.
    public static let lastSettingsPane = SettingKey("lastSettingsPane", default: "General")
    public static let pinnedWindowFrame = SettingKey("pinnedWindowFrame", default: "")
    public static let samplesSeeded = SettingKey("samplesSeeded", default: false)
    /// Whether the person has been offered, or has answered, the first-launch offer to import another app's history.
    public static let importOffered = SettingKey("importOffered", default: false)
    /// Whether setup has already offered "Launch Pesto at login" turned on (ADR 0012); this Mac's own state.
    public static let loginItemOffered = SettingKey("loginItemOffered", default: false)
    public static let onboardingDefaultsOffered = SettingKey("onboardingDefaultsOffered", default: false)
    /// Whether the iPhone and iPad welcome has been shown, finished or skipped (ADR 0012); this device's own state.
    public static let welcomeShown = SettingKey("welcomeShown", default: false)
    /// Whether the one-time AutoFill tip has been shown or answered on iPhone and iPad (ADR 0012).
    public static let autoFillTipShown = SettingKey("autoFillTipShown", default: false)
    /// Whether the one-time "Add copies when Pesto opens" banner has been shown on iPhone and iPad (ADR 0012).
    public static let addCopiesTipShown = SettingKey("addCopiesTipShown", default: false)
    /// iOS: a restore in place of an unreadable history began and has not returned, so the next launch says so.
    public static let recoveryRestoreUnfinished = SettingKey("recoveryRestoreUnfinished", default: false)
    /// Whether the one-time reminder about clips with neither sync nor a recent backup was on screen (ADR 0012).
    public static let clipsAtRiskShown = SettingKey("clipsAtRiskShown", default: false)
    /// Ids of snippet suggestions (a starter's id, or a clip's UUID) the person dismissed, one per line.
    public static let dismissedSnippetSuggestions = SettingKey("dismissedSnippetSuggestions", default: "")
    /// Ids of collection suggestions the person dismissed, one per line.
    public static let dismissedCollectionSuggestions = SettingKey("dismissedCollectionSuggestions", default: "")
    /// iOS: whether the inline placeholder hint above a Snippets smart collection has been dismissed.
    public static let dismissedSnippetHint = SettingKey("dismissedSnippetHint", default: false)
    /// Comma-separated IDs of dismissed offline `AppAnnouncement` banners.
    public static let dismissedAnnouncementIDs = SettingKey("dismissedAnnouncementIDs", default: "")
    /// macOS: the version and build whose bundle Launch Services was last asked to read again
    /// (`BundleRegistrationRefresh`).
    public static let bundleRegistrationStamp = SettingKey("bundleRegistrationStamp", default: "")
    public static let installPromptSuppressed = SettingKey("installLocationPromptSuppressed", default: false)
    public static let previewEncryptionVersion = SettingKey("previewEncryptionVersion", default: 0)
    public static let metadataSealingVersion = SettingKey("metadataSealingVersion", default: 0)
    public static let embeddingSealingVersion = SettingKey("embeddingSealingVersion", default: 0)
    public static let ciphertextBindingVersion = SettingKey("ciphertextBindingVersion", default: 0)
    public static let classifierVersion = SettingKey("classifierVersion", default: 0)
    public static let clipRepairVersion = SettingKey("clipRepairVersion", default: 0)
    public static let secretMaskVersion = SettingKey("secretMaskVersion", default: 0)
    public static let tombstoneHashSealingVersion = SettingKey("tombstoneHashSealingVersion", default: 0)
    public static let authenticationWindowMigrated = SettingKey("authenticationWindowMigrated", default: false)
    public static let spotlightIndexRemoved = SettingKey("spotlightIndexRemoved", default: false)
    public static let legacyPreferencesCopied = SettingKey("legacyPreferencesCopied", default: false)
    public static let legacyAIKeysRemoved = SettingKey("legacyAIKeysRemoved", default: false)
    public static let shelfSuggestionsArmedAt = SettingKey("shelfSuggestionsArmedAt", default: 0)
    public static let shelfSuggestionsLastShownAt = SettingKey("shelfSuggestionsLastShownAt", default: 0)
    /// When the last usage suggestion showed (ADR 0012), in seconds since 1970: they stay a week apart.
    public static let usageSuggestionLastShownAt = SettingKey("usageSuggestionLastShownAt", default: 0)
    public static let shelfSuggestionDeclines = SettingKey("shelfSuggestionDeclines", default: 0)
    public static let shelfSuggestionLedger = SettingKey("shelfSuggestionLedger", default: "")
    /// `UsageEvidence` as JSON: counts per day for the past two weeks and review rows already seen.
    public static let usageEvidence = SettingKey("usageEvidence", default: "")
    public static let clickHintShownCount = SettingKey("clickHintShownCount", default: 0)
    public static let doubleClickPasted = SettingKey("doubleClickPasted", default: false)

    // MARK: Switches only a UI test sets

    public static let uitestAuthenticationGranted = SettingKey("uitestAuthenticationGranted", default: false)
    public static let uitestAuthenticationUnavailable = SettingKey("uitestAuthenticationUnavailable", default: false)
    public static let uitestForcesSceneCapture = SettingKey("uitestForcesSceneCapture", default: false)
    public static let uitestShowsWelcome = SettingKey("uitestShowsWelcome", default: false)
    public static let uitestShowsAutoFillTip = SettingKey("uitestShowsAutoFillTip", default: false)
    public static let uitestShowsClipsAtRisk = SettingKey("uitestShowsClipsAtRisk", default: false)

    /// Every key's name, for the tests that keep the list honest.
    public static let allNames: [String] = [
        appearanceMode.name, accentColorHex.name, appTheme.name, appThemeDark.name, appIcon.name, matchesAppIcon.name,
        cardSize.name,
        cardWidth.name, shelfPosition.name, shelfSurface.name,
        retentionDays.name, retentionMaxItems.name, clearOnScreenLock.name, clearOnQuit.name,
        ruleStripTracking.name, ruleTrimWhitespace.name, ruleNormalizeLineEndings.name,
        ruleRemoveDuplicateSpaces.name, doubleCopyAppend.name, additionalExcludedBundleIDs.name,
        skipSensitiveMedia.name, nsfwMode.name, learnsFromChoices.name, keepsRemoteCopies.name, syncEnabled.name,
        syncIncludesSecrets.name,
        syncFolderPath.name,
        syncFolderBookmark.name, syncDeviceSerial.name, addsCopiesOnOpen.name, cardTapAction.name,
        automaticCaptureStatus.name,
        lastSeenPasteboardChange.name, lastConsumedPasteboardChange.name,
        quickInsertEnabled.name, keyboardEnabled.name, autoFillEnabled.name, widgetsEnabled.name,
        showsClipsOutsideWhileLocked.name, keyboardCollections.name, defaultPasteCollectionID.name,
        hiddenMobileCollections.name, lockedCollections.name,
        keyboardReturnsAfterInsert.name, keyboardCapture.name, keyboardSize.name, widgetLastCopy.name, widgetPages.name,
        deviceID.name,
        opensQuickMenuAtCursor.name,
        screenSharingPrivacy.name,
        stripMetadataOnDragOut.name,
        biometricLockEnabled.name,
        biometricLockTimeoutMinutes.name, historyLockSwitchedOnAt.name, lastManualBackup.name, lastRestoredBackup.name,
        autoBackupEnabled.name, autoBackupFolder.name, autoBackupHeader.name, autoBackupLastDate.name,
        autoBackupLastBytes.name, autoBackupIncludesSecrets.name, autoBackupSkippedLarge.name,
        autoBackupLastClipCount.name, autoBackupPausedAfterClear.name, autoBackupDeleteFailed.name,
        autoBackupRunsAutomatically.name,
        autoBackupProtection.name, autoBackupProblem.name,
        authenticationGraceMinutes.name, linkPreviews.name,
        appleIntelligenceEnabled.name, pinnedWindowAutoPaste.name, stackAdvanceKey.name, pictureSaveFolder.name,
        soundEffects.name,
        searchHistory.name,
        hasOnboarded.name, showMenuBarIcon.name, shelfSuggestionsEnabled.name, pinnedAppChipBundleIDs.name,
        rememberFillIns.name,
        overlayHotkeyKeyCode.name,
        overlayHotkeyModifiers.name,
        quickPasteHotkeyKeyCode.name,
        quickPasteHotkeyModifiers.name, pastePlainHotkeyKeyCode.name, pastePlainHotkeyModifiers.name,
        togglePinnedWindowHotkeyKeyCode.name, togglePinnedWindowHotkeyModifiers.name,
        toggleCaptureHotkeyKeyCode.name, toggleCaptureHotkeyModifiers.name,
        toggleClipContentsHotkeyKeyCode.name, toggleClipContentsHotkeyModifiers.name,
        settingsWindowFrame.name, lastSettingsPane.name, declinedAutoPaste.name, hadAccessibility.name,
        pinnedWindowFrame.name,
        samplesSeeded.name, importOffered.name, loginItemOffered.name, onboardingDefaultsOffered.name,
        welcomeShown.name, autoFillTipShown.name, addCopiesTipShown.name, clipsAtRiskShown.name,
        recoveryRestoreUnfinished.name,
        dismissedSnippetSuggestions.name,
        dismissedCollectionSuggestions.name,
        dismissedSnippetHint.name,
        dismissedAnnouncementIDs.name,
        installPromptSuppressed.name, bundleRegistrationStamp.name,
        previewEncryptionVersion.name, metadataSealingVersion.name, embeddingSealingVersion.name,
        ciphertextBindingVersion.name, classifierVersion.name, clipRepairVersion.name, secretMaskVersion.name,
        tombstoneHashSealingVersion.name,
        authenticationWindowMigrated.name, spotlightIndexRemoved.name,
        legacyPreferencesCopied.name,
        legacyAIKeysRemoved.name,
        shelfSuggestionsArmedAt.name,
        shelfSuggestionsLastShownAt.name, usageSuggestionLastShownAt.name,
        shelfSuggestionDeclines.name,
        shelfSuggestionLedger.name, usageEvidence.name, clickHintShownCount.name, doubleClickPasted.name,
        uitestAuthenticationGranted.name, uitestAuthenticationUnavailable.name, uitestForcesSceneCapture.name,
        uitestShowsWelcome.name, uitestShowsAutoFillTip.name, uitestShowsClipsAtRisk.name
    ]
}
