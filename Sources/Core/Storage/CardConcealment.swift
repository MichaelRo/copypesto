// SPDX-License-Identifier: MIT

/// Whether a card is covered (for screen sharing, or because it is sensitive and has not been shown), and so which of
/// its other ways of showing the clip must be switched off: the hover popover, Quick Look, an AI action's answer and a
/// drag, each of which shows or hands out what the cover hides.
public struct CardConcealment: Equatable, Sendable {
    public let isConcealed: Bool
    public let isNSFWBlurred: Bool
    /// Decode JWT reads a hidden token after the same authentication as Show (ADR 0003), so it is the one way in a
    /// masked cover allows; a screen share, Hide Clip Contents or a content filter cover does not.
    public let allowsDecode: Bool
    /// The person's own title is not part of what a cover hides (1Password and Keychain show a name and hide the
    /// value), except under the screen-share cover and Hide Clip Contents, which show no title anywhere (ADR 0015).
    public let showsPersonTitle: Bool
    /// Masked text secrets keep their source app foot glow (ADR 0003); screen-share, NSFW, and pending covers do not.
    public let allowsFootGlow: Bool
    /// Dragging is blocked under screen-share / Hide Clip Contents and pending analysis; masked secrets and NSFW cards
    /// may still be dragged inside Pesto to organize collections (`allowsExternalDrag` blocks external drag-out until
    /// revealed, and credentials never drag out).
    private let allowsUnblockedDrag: Bool
    /// Password-manager credential copies (ADR 0004) are never exported via drag-and-drop to external apps.
    private let isCredential: Bool

    public init(screenShareBlur: Bool, sensitiveBlur: Bool) {
        isConcealed = screenShareBlur || sensitiveBlur
        isNSFWBlurred = sensitiveBlur
        allowsDecode = false
        showsPersonTitle = !screenShareBlur
        allowsFootGlow = !screenShareBlur && !sensitiveBlur
        allowsUnblockedDrag = !screenShareBlur
        isCredential = false
    }

    /// `nsfwBlurred` is a picture or clip blurred by the content filter; `maskedSecret` is a clip whose preview is a
    /// mask (a card number, a key), which stays covered until `secretShown` says its Show is running.
    /// `pendingAnalysis` is a clip saved before it was read and screened (`ClipboardItem.analysisPending`): it is
    /// covered
    /// until the verdict, because what it holds might be what the verdict hides.
    public init(
        screenShareBlur: Bool, nsfwBlurred: Bool, maskedSecret: Bool, secretShown: Bool, pendingAnalysis: Bool = false,
        isCredential: Bool = false
    ) {
        isConcealed = screenShareBlur || pendingAnalysis || nsfwBlurred || (maskedSecret && !secretShown)
        isNSFWBlurred = nsfwBlurred
        allowsDecode = !screenShareBlur && !nsfwBlurred && !pendingAnalysis
        showsPersonTitle = !screenShareBlur
        allowsFootGlow = !screenShareBlur && !nsfwBlurred && !pendingAnalysis
        allowsUnblockedDrag = !screenShareBlur && !pendingAnalysis
        self.isCredential = isCredential
    }

    /// Standard surface concealment for a stored clip. Uses `sensitivityRaw != nil` so an unknown future category
    /// synced from a newer version still stays concealed.
    public init(
        item: ClipboardItem,
        nsfwMode: NSFWMode,
        screenShare: Bool = false,
        nsfwShown: Bool = false,
        secretShown: Bool = false,
        readsPictureText: Bool = StorageService.readsImages(in: RuntimeConfiguration.current)
    ) {
        self.init(
            screenShareBlur: screenShare,
            nsfwBlurred: item.isCoveredByContentFilter(in: nsfwMode) && !nsfwShown,
            maskedSecret: item.sensitivityRaw != nil,
            secretShown: secretShown,
            pendingAnalysis: Self.waitsForVerdict(
                type: item.type, analysisPending: item.analysisPending, nsfwMode: nsfwMode,
                readsPictureText: readsPictureText
            ),
            isCredential: item.sensitivityRaw != nil && item.isKeptConcealedCopy
        )
    }

    /// Stricter concealment for exits outside Pesto (Shortcuts, Quick Insert, Widgets): never reveals secrets or
    /// content-filtered clips, and holds every clip whose analysis is still pending regardless of picture-OCR settings.
    public static func forOutsideExit(item: ClipboardItem, nsfwMode: NSFWMode) -> CardConcealment {
        CardConcealment(
            screenShareBlur: false,
            nsfwBlurred: item.isCoveredByContentFilter(in: nsfwMode),
            maskedSecret: item.sensitivityRaw != nil,
            secretShown: false,
            pendingAnalysis: item.analysisPending,
            isCredential: item.sensitivityRaw != nil && item.isKeptConcealedCopy
        )
    }

    /// A clip saved before it was judged stays covered until its verdict (ADR 0006). A picture waits while the content
    /// filter screens pictures and while its text will be read for secrets (ADR 0003): a photo of a card is not
    /// known for what it is until that reading ends, so it never draws first. Only a picture that nothing can hide
    /// shows at once.
    public static func waitsForVerdict(
        type: ClipboardType, analysisPending: Bool, nsfwMode: NSFWMode,
        readsPictureText: Bool = StorageService.readsImages(in: RuntimeConfiguration.current)
    )
    -> Bool {
        analysisPending && (type != .image || nsfwMode.detectsContent || readsPictureText)
    }

    public var allowsHoverDetail: Bool {
        !isConcealed
    }

    public var allowsQuickLook: Bool {
        !isConcealed
    }

    public var allowsAIActions: Bool {
        !isConcealed
    }

    public var allowsDrag: Bool {
        allowsUnblockedDrag
    }

    /// Whether the clip's content may be handed out to external apps on drag-and-drop.
    /// Unrevealed masked secrets, Always Cover, blurred NSFW, screen-share covers, pending clips, and
    /// password-manager credential copies may only carry internal own-process clip IDs (so organizing into collections
    /// still works without risking an accidental unauthenticated leak to Slack/Chrome/Notes).
    public var allowsExternalDrag: Bool {
        !isConcealed && !isCredential
    }
}
