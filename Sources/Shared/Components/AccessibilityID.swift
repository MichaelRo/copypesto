// SPDX-License-Identifier: MIT

/// Accessibility identifiers shared by the app and the UI-test target (which compiles this file too).
enum AccessibilityID {
    static let overlayPanel = "pesto-overlay"
    static let quickMenuPanel = "pesto-quick-menu"
    static let toast = "pesto-toast"
    static let pinnedPanel = "pesto-pinned"
    static let setUpBackupButton = "set-up-backup"
    static let backupSwitch = "backup-switch"
    static let syncSwitch = "sync-switch"
    static let syncSetUpButton = "sync-set-up-button"
    static let syncStatus = "sync-status"
    static let syncPairingWords = "sync-pairing-words"
    static let syncSecretsToggle = "sync-secrets-toggle"
    static let syncTurnOnButton = "sync-turn-on"
    static let syncJoinButton = "sync-join"
    static let syncAskAnotherMacButton = "sync-ask-another-mac"
    static let syncChooseFolderButton = "sync-choose-folder"
    static let syncEnterRecoveryKeyButton = "sync-enter-recovery-key"
    static let syncShowPairingCodeButton = "sync-show-pairing-code"
    static let syncDeviceList = "sync-device-list"
    static let syncPairingCodeImage = "sync-pairing-code-image"
    static let syncShowNewCodeButton = "sync-show-new-code"
    static let syncRecoveryKeyField = "sync-recovery-key-field"
    static let syncRecoveryKeyText = "sync-recovery-key-text"
    static let syncAllowButton = "sync-allow"
    static let syncDenyButton = "sync-deny"
    static let syncResetButton = "sync-reset"
    static let syncLeaveButton = "sync-leave"
    static let syncChangeFolderButton = "sync-change-folder"
    static let syncPauseButton = "sync-pause"
    static let backupChangeFolderButton = "backup-change-folder"
    static let backupIncludesSecretsToggle = "backup-includes-secrets"
    static let showRecoveryKeyButton = "show-recovery-key"
    static let authenticationUnavailable = "authentication-unavailable"
    static let applyHeldBackSettings = "apply-held-back-settings"
    static let revealHiddenClip = "reveal-hidden-clip"
    static let shownSecretPicture = "shown-secret-picture"
    static let decodeJWTCopyPayload = "decode-jwt-copy-payload"
    static let shelfAuthenticationPrompt = "shelf-authentication-prompt"
    static let autoBackupNowButton = "auto-backup-now"
    static let backupStatus = "backup-status"
    static let onboardingMoreOptions = "onboarding-more-options"
    static let showWelcomeButton = "show-welcome"
    static let copyDiagnosticsButton = "copy-diagnostics"
    static let aboutCompanionLink = "about-companion-link"
    static let syncCompanionLink = "sync-companion-link"
    static let onboardingDevicesToggle = "onboarding-devices"
    static let onboardingLinkPreviewsToggle = "onboarding-link-previews"
    static let onboardingRetentionPicker = "onboarding-retention"
    static let onboardingUpdatesToggle = "onboarding-updates"
    static let onboardingLockToggle = "onboarding-lock"
    static let snippetNameField = "snippet-name"
    static let snippetTextEditor = "snippet-text"
    static let snippetSaveButton = "snippet-save"
    static let aiResultPasteButton = "ai-result-paste"
    static let aiResultCopyButton = "ai-result-copy"
    static let aiResultCover = "ai-result-cover"
    static let aiReadNextPartButton = "ai-read-next-part"
    static let aiCancelPartButton = "ai-cancel-part"
    static let aiTryAgainButton = "ai-try-again"
    static let aiCombineButton = "ai-combine"
    static let editSnippetButton = "snippet-edit"
    static let deleteSnippetButton = "snippet-delete"
    static let deleteSnippetConfirmButton = "snippet-delete-confirm"
    static let resumeBackupButton = "resume-backup"
    static let resumeSyncButton = "resume-sync"
    static let deleteUnreadableClipsButton = "delete-unreadable-clips"
    static let restoreBackupButton = "restore-backup-button"
    static let restoreCounts = "restore-counts"
    static let backupPassphraseField = "backup-passphrase"
    static let backupRepeatField = "backup-passphrase-repeat"
    static let backupSaveButton = "backup-save"
    static let importPasteButton = "import-paste-button"
    static let importMaccyButton = "import-maccy-button"
    static let importAlfredButton = "import-alfred-button"
    static let importCopyClipButton = "import-copyclip-button"
    static let importPastebotButton = "import-pastebot-button"
    static let importPastePalButton = "import-pastepal-button"
    static let importCleanClipButton = "import-cleanclip-button"
    static let importPasteNowButton = "import-pastenow-button"
    static let importClipyButton = "import-clipy-button"
    static let importFlycutButton = "import-flycut-button"
    static let importUnclutterButton = "import-unclutter-button"
    static let importSnippetsButton = "import-snippets-button"
    static let importOtherFileButton = "import-other-file-button"
    static let otherFileSheet = "other-file-sheet"
    static let otherFileContinueButton = "other-file-continue"
    static let importFromAppMenu = "import-from-app-menu"
    static let importPasteConfirm = "import-paste-confirm"
    static let importOfferBanner = "import-offer-banner"
    static func foundOnThisMacRow(_ source: String) -> String {
        "found-on-this-mac-\(source)"
    }

    static let importOfferImportButton = "import-offer-import"
    static let importOfferDismissButton = "import-offer-dismiss"
    static let importPreviewSheet = "import-preview-sheet"
    static let importPreviewHistoryToggle = "import-preview-history-toggle"
    static let importPreviewExpiring = "import-preview-expiring"
    static let importPreviewLimits = "import-preview-limits"
    static let importPreviewCancel = "import-preview-cancel"
    static let importProgress = "import-progress"
    static let importProgressCancel = "import-progress-cancel"
    static let importResult = "import-result"
    static let settingsWindow = "net.copypesto.pesto.settings"
    static let onboardingWindow = "pesto-onboarding"
    static let aboutWindow = "pesto-about"
    static let textEditWindow = "pesto-edit-text"
    static let textEditor = "edit-text-editor"
    static let textEditCancelButton = "edit-text-cancel"
    static let textEditMessage = "edit-text-message"
    static let shelfEmptyStateAsk = "shelf-empty-state-ask"
    static let clipInspectorTitle = "clip-inspector-title"
    static let clipInspectorMakeSnippet = "clip-inspector-make-snippet"
    static let clipCardInsertMenu = "clip-card-insert"
    static let makeQuestionMenuItem = "make-question"
    static let clipWindowQuestions = "clip-window-questions"
    static let snippetNote = "clip-window-snippet-note"
    static let clipInspectorPreview = "clip-inspector-preview"
    static let clipInspectorNote = "clip-inspector-note"
    static let clipInspectorTagField = "clip-inspector-tag-field"
    static let clipInspectorCollection = "clip-inspector-collection"
    static let clipInspectorPinned = "clip-inspector-pinned"
    static let clipInspectorColor = "clip-inspector-color"
    static let clipInspectorExpiry = "clip-inspector-expiry"
    static let clipInspectorShortcut = "clip-inspector-shortcut"
    static let clipInspectorMore = "clip-inspector-more"

    static let accessibilityBanner = "overlay-accessibility-banner"
    static let userErrorBanner = "overlay-user-error-banner"
    static let undoBanner = "overlay-undo-banner"
    static let shareCoverBanner = "overlay-share-cover-banner"
    static let shareCoverShowButton = "overlay-share-cover-show"
    static let settingsContentCover = "settings-content-cover"
    static let undoButton = "overlay-undo-button"
    static let storageBanner = "overlay-storage-banner"
    static let shelfEmptyState = "shelf-empty-state"
    static let shelfEmptyStateAction = "shelf-empty-state-action"
    static let shelfEmptyStateAdvice = "shelf-empty-state-advice"
    static let clickHint = "shelf-click-hint"
    static let card = "clipboard-card"
    static let cardDetailPopover = "card-detail-popover"
    static let pasteAllButton = "action-paste-all"
    static let pasteOneByOneButton = "action-paste-one-by-one"
    static let deleteSelectedButton = "action-delete-selected"
    static let pinSelectedButton = "action-pin-selected"
    static let moveSelectedMenu = "action-move-selected"
    static let markSelectedMenu = "action-mark-selected"
    static let privacySelectedMenu = "action-privacy-selected"
    static let deleteConfirmButton = "delete-confirm"
    static let deleteConfirmName = "delete-confirm-name"
    static let stackCancelButton = "stack-cancel"
    static let stackAdvanceKeyMenu = "stack-advance-key"
    static let fillInPasteButton = "fill-in-paste"
    static let snippetQuestionName = "snippet-question-name"
    static let deleteCancelButton = "delete-cancel"
    static let hardSecretConfirmationCard = "hard-secret-confirmation"
    static let hardSecretConfirmButton = "hard-secret-confirm"
    static let hardSecretCancelButton = "hard-secret-cancel"

    static let searchButton = "toolbar-search"
    static let newCollectionButton = "toolbar-new-collection"
    static let settingsButton = "toolbar-settings"
    static let floatingWindowButton = "toolbar-floating-window"
    static let searchField = "search-field"
    static let searchClearButton = "search-clear"
    static let searchFieldFrame = "search-field-frame"
    static let askButton = "search-ask"
    static let aiUnavailableNotice = "ai-unavailable-notice"
    static let searchCancelButton = "search-cancel"
    static let announcementBanner = "overlay-announcement-banner"
    static let announcementPrimaryButton = "overlay-announcement-primary"
    static let announcementDismissButton = "overlay-announcement-dismiss"
    static let excludedCopyBanner = "overlay-excluded-copy-banner"
    static let excludedCopyKeepButton = "overlay-excluded-copy-keep"
    static let excludedCopyDismissButton = "overlay-excluded-copy-dismiss"
    static let announcementQRCode = "overlay-announcement-qr"
    static let announcementOpenStoreButton = "overlay-announcement-open-store"
    static let announcementDoneButton = "overlay-announcement-done"
    static let customDateRangeRow = "custom-date-range-row"
    static let customDateApplyButton = "custom-date-range-apply"
    static let customDateClearButton = "custom-date-range-clear"
    static let collectionNameField = "collection-name-field"
    static let collectionOtherColor = "collection-other-color"

    static func filterChip(_ label: String) -> String {
        "filter-chip-\(label)"
    }

    static func filterGroup(_ caption: String) -> String {
        "filter-group-\(caption)"
    }

    static func appChip(_ bundleID: String) -> String {
        "app-chip-\(bundleID)"
    }

    static func tagChip(_ tag: String) -> String {
        "tag-chip-\(tag)"
    }

    static func collectionChip(_ name: String) -> String {
        "collection-chip-\(name)"
    }

    /// Settings fields
    static let excludedAppField = "settings-excluded-app-field"
    static let matchAppIconToggle = "settings.matchAppIcon"

    static func setupChoice(_ choice: String) -> String {
        "setup-choice-\(choice)"
    }

    static let setupReviewButton = "settings-review-setup"
    static let setupReviewSheet = "setup-review-sheet"
    static let setupReviewDone = "setup-review-done"
    static let setupReviewAllSet = "setup-review-all-set"
    static let setupReviewWorthALook = "setup-review-worth-a-look"
    static let setupReviewEverythingElse = "setup-review-everything-else"

    static func settingsChoice(_ setting: String, _ value: String) -> String {
        "settings-choice-\(setting)-\(value)"
    }

    static func settingsSearchResult(_ title: String) -> String {
        "settings-search-result-\(title)"
    }

    static let settingsPreviewShelf = "settings-preview-shelf"
    static let settingsPreviewCard = "settings-preview-card"
    static let clearEverythingButton = "settings-clear-everything"
    static func privacyFact(_ name: String) -> String {
        "settings-privacy-fact-\(name)"
    }

    static func snippetPlaceholderMeaning(_ token: String) -> String {
        "settings-snippet-placeholder-\(token)"
    }

    static func shortcutRecorder(_ id: UInt32) -> String {
        "settings-shortcut-\(id)"
    }

    static func shortcutMenu(_ id: UInt32) -> String {
        "settings-shortcut-menu-\(id)"
    }

    static func addSuggestedCollection(_ id: String) -> String {
        "settings-add-suggested-collection-\(id)"
    }

    static func addSnippetStarter(_ id: String) -> String {
        "settings-add-snippet-starter-\(id)"
    }

    static let snippetNeedsPlaceholder = "settings-snippet-needs-placeholder"
    static let restoreSettingsToggle = "settings-restore-settings-toggle"
    static let doubleCopyToggle = "settings-double-copy"
    static let addExcludedAppButton = "settings-add-excluded-app"
    static func removePinnedShortcut(_ slot: Int) -> String {
        "settings-remove-pinned-shortcut-\(slot)"
    }

    static let forgetAllLearnedRules = "settings-forget-all-learned-rules"

    static func forgetLearnedRule(_ id: String) -> String {
        "settings-forget-learned-\(id)"
    }

    static func showLearnedRule(_ id: String) -> String {
        "settings-show-learned-\(id)"
    }

    static func learnedRuleText(_ id: String) -> String {
        "settings-learned-text-\(id)"
    }

    static func showLearnedRuleInHistory(_ id: String) -> String {
        "settings-learned-in-history-\(id)"
    }

    static let addLearnedRule = "settings-add-learned-rule"
    static let learnedRuleKind = "settings-learned-rule-kind"
    static let learnedRuleSite = "settings-learned-rule-site"
    static let learnedRuleApp = "settings-learned-rule-app"
    static let learnedRuleBundleID = "settings-learned-rule-bundle-id"
    static let learnedRuleAddConfirm = "settings-learned-rule-add"

    static func removeExcludedApp(_ bundleID: String) -> String {
        "settings-remove-excluded-\(bundleID)"
    }

    static func allowExclusion(_ bundleID: String) -> String {
        "settings-allow-exclusion-\(bundleID)"
    }

    static func revokeExclusionAllowance(_ bundleID: String) -> String {
        "settings-revoke-exclusion-\(bundleID)"
    }

    static let launchAtLoginToggle = "settings-launch-at-login"
    static let launchAtLoginUnavailable = "settings-launch-at-login-unavailable"

    /// History lock
    static let lockOverlay = "history-lock-overlay"
    static let unlockButton = "history-unlock-button"

    /// Confirmations
    static let clearConfirmDelete = "clear-confirm-delete"
    static let clearConfirmCancel = "clear-confirm-cancel"

    /// Settings
    static func syncApprover(_ deviceID: String) -> String {
        "sync-approver-\(deviceID)"
    }

    static func settingsSidebar(_ section: String) -> String {
        "settings-sidebar-\(section)"
    }

    static let onboardingWelcomePage = "onboarding-page-welcome"
    static let onboardingDemo = "onboarding-demo"
    static let onboardingPracticePage = "onboarding-page-practice"
    static let onboardingPracticeField = "onboarding-practice-field"
    static let onboardingCopySampleButton = "onboarding-copy-sample"
    static let onboardingPasteboardNote = "onboarding-pasteboard-note"
    static let onboardingContinueButton = "onboarding-continue"
    static let onboardingTurnOnButton = "onboarding-turn-on"
    static let keychainPage = "keychain-page"
    static let keychainContinueButton = "keychain-continue"
    static let keychainQuitButton = "keychain-quit"
    static let onboardingNotNowButton = "onboarding-not-now"
    static let onboardingDoneButton = "onboarding-done"
    static let onboardingMoreOptionsDone = "onboarding-more-options-done"
    static let onboardingBackButton = "onboarding-back"

    static let permissionCompanion = "permission-companion"
    static let permissionCompanionClose = "permission-companion-close"
    static let permissionCompanionTile = "permission-companion-tile"
    static let permissionCompanionBack = "permission-companion-back"

    /// Shelf suggestions
    static let shelfSuggestionBanner = "shelf-suggestion-banner"
    static let shelfSuggestionAcceptButton = "shelf-suggestion-accept"
    static let shelfSuggestionDeclineButton = "shelf-suggestion-decline"
    static let shelfSuggestionsSettingsToggle = "settings-shelf-suggestions"
    static let resetSuggestionsButton = "settings-reset-suggestions"
}
