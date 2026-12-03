// SPDX-License-Identifier: MIT

/// What the menu needs to know about one clip, as plain values: the type, whether it is covered, hidden or shown, and
/// what it carries. A fact that depends on a closure only the host has (a copy-only floating window cannot paste) is
/// passed in `unavailable`.
public struct CardMenuFacts: Equatable, Sendable {
    public enum Platform: Sendable { case mac, iOS }

    /// Whether the clip is covered and can be shown, or shown and can be hidden again.
    public enum Reveal: Sendable { case none, canShow, canHide }

    public var platform: Platform
    public var type: ClipboardType
    /// Covered for a screen share or by Hide Clip Contents: only paste, copy, Show and Delete remain (ADR 0028).
    public var isCovered = false
    /// A mask or a content-filter blur hides the clip (`CardConcealment.isConcealed`).
    public var isConcealed = false
    /// A secret the scan or the person hid (`sensitivity != nil`).
    public var isHiddenSecret = false
    public var reveal = Reveal.none
    public var isPending = false
    public var hasRecognizedText = false
    public var hasLinkPreview = false
    public var hasOpenableLink = false
    public var hasRevealableFile = false
    public var hasEntityActions = false
    public var hasPasteSplit = false
    public var canEditText = false
    public var canEditSnippet = false
    public var secretChoice: SecretChoice?
    /// The app a copy came from, when Always Cover Clips from that app is offered (ADR 0093): a known source app, no
    /// rule for it yet and "Learn from my choices" on. Nil offers nothing.
    public var coverAppName: String?
    public var unavailable: Set<CardMenuEntry> = []

    public init(platform: Platform, type: ClipboardType) {
        self.platform = platform
        self.type = type
    }
}
