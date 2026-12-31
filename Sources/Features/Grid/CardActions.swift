// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftData
import SwiftUI

/// What a card can ask the shelf to do. The shelf builds one value for all its cards and puts it in the environment;
/// each action takes the clip it is about. An action that is absent hides its menu command, so a card with none (a
/// preview, a snapshot, the sample strip) is a plain card, and the small menu at the cursor supplies only a click.
struct CardActions: Equatable {
    static func == (lhs: CardActions, rhs: CardActions) -> Bool {
        (lhs.paste == nil) == (rhs.paste == nil) && (lhs.click == nil) == (rhs.click == nil)
    }

    var loadHoverClip: (@MainActor (UUID, Bool, Bool, Bool) async -> HoverClip?)?
    var allowsHoverClip: (@MainActor (UUID, UUID?) -> Bool)?
    var copyHoverText: (@MainActor (UUID) async -> Bool)?
    var detailDismissed: (@MainActor () -> Void)?
    var pointerEntered: (@MainActor () -> Void)?
    var click: (@MainActor (ClipboardItem, ShelfClick) -> Void)?
    /// Pastes the clip into the app behind the shelf. Absent where a card cannot paste (a copy-only floating window).
    var paste: (@MainActor (ClipboardItem) -> Void)?
    var aiAction: (@MainActor (ClipboardItem, AIAction) -> Void)?
    /// Marks a clip sensitive or not.
    var toggleSensitive: (@MainActor (ClipboardItem) -> Void)?
    /// Always Cover Clips from the app this clip came from (ADR 0003).
    var alwaysCoverApp: (@MainActor (ClipboardItem) -> Void)?
    /// What that command names, asked when the menu opens; nil offers nothing.
    var coverAppOffer: (@MainActor (ClipboardItem) -> String?)?
    /// Treat as Secret: hides a text clip with its whole preview masked, and learns its exact text (ADR 0003).
    var treatAsSecret: (@MainActor (ClipboardItem) -> Void)?
    /// Not a Secret: shows a text the scan's heuristics hid, after Touch ID or the password (ADR 0003).
    var notASecret: (@MainActor (ClipboardItem) -> Void)?
    /// Sets or clears a clip's expiry; `nil` removes it.
    var setExpiry: (@MainActor (ClipboardItem, Date?) -> Void)?
    var quickLook: (@MainActor (ClipboardItem) -> Void)?
    /// Asks the person to authenticate inside the shelf; nil falls back to the system dialog.
    var authenticate: (@MainActor (String) async -> Bool)?
    /// Decode JWT on a hidden token: authenticates like Show, then reads the header and payload (ADR 0003). Nil when
    /// the person did not authenticate.
    var decodeJWT: (@MainActor (ClipboardItem) async -> JWTDecodeResult?)?
    /// The Decode JWT popover opened (its keys) or closed (nil), so Escape closes it and Return copies the payload.
    var decodePopoverKeys: (@MainActor (DecodePopoverKeys?) -> Void)?
    /// Copy Payload: puts text read from a hidden clip on the pasteboard, concealed.
    var copyProtectedText: (@MainActor (String) -> Void)?
    var pasteAs: (@MainActor (ClipboardItem, TextTransform) -> Void)?
    /// Pastes the parts of a text clip one by one, as a stack (ADR 0009).
    var pasteSplit: (@MainActor (ClipboardItem, StackSplit) -> Void)?
    /// Writes the transformed text to the pasteboard without closing the shelf or pasting.
    var copyTransformed: (@MainActor (ClipboardItem, TextTransform) -> Void)?
    /// Writes the clip to a temporary file and puts that file on the pasteboard without pasting.
    var copyAsFile: (@MainActor (ClipboardItem) -> Void)?
    /// Writes the clip to a temporary file and pastes it into the app behind the shelf.
    var pasteAsFile: (@MainActor (ClipboardItem) -> Void)?
    /// The JSON and Markdown entries this clip qualifies for (ADR 0009). Asked when the menu opens, never while the
    /// card draws; empty while the history is locked.
    var structuredTransforms: (@MainActor (ClipboardItem) -> [TextTransform])?
    /// An entity quick action (Call, Compose Email, Open in Maps).
    var entityAction: (@MainActor (EntityDetector.Entity) -> Void)?
    /// Builds an AppKit `CardDragSession` (supporting single or multi-select drag) when dragging starts on this card.
    var buildDragSession: (@MainActor (ClipboardItem, NSPoint, (Int) -> NSImage?) -> CardDragSession?)?
    /// Picks a pinned hotkey slot (1 to 9), or `nil` to clear it.
    var assignHotkey: (@MainActor (ClipboardItem, Int?) -> Void)?
    var togglePin: (@MainActor (ClipboardItem) -> Void)?
    /// Opens the Clip window with its text ready to edit (ADR 0016); the shelf stays open behind it.
    var editText: (@MainActor (ClipboardItem) -> Void)?
    /// Opens the Clip window on any clip (⌘I): its details, and its text when Edit Text is offered (ADR 0016).
    var showDetails: (@MainActor (ClipboardItem) -> Void)?
    /// Writes the clip to the pasteboard without pasting or closing the shelf.
    var copy: (@MainActor (ClipboardItem) -> Void)?
    /// Whether a picture offers Copy Recognized Text (ADR 0009): asked when the menu opens or the hover card is about
    /// to
    /// show, never while a card draws. False while the history is locked.
    var recognizedTextOffered: (@MainActor (ClipboardItem) -> Bool)?
    /// Writes the whole text read in a picture to the pasteboard; false when nothing was written.
    var copyRecognizedText: (@MainActor (ClipboardItem) -> Bool)?
    /// Copy As on a colour clip or URL title: puts this text on the clipboard.
    var copyText: (@MainActor (ClipboardItem, String) -> Void)?
    /// Copy plain text as protected/concealed on the pasteboard (e.g. a Wi-Fi QR password).
    var copySecretText: (@MainActor (ClipboardItem, String) -> Void)?
    /// Writes raw image data to the pasteboard.
    var copyImageData: (@MainActor (ClipboardItem, Data) -> Void)?
    /// Writes an image (e.g. URL preview image) to the pasteboard.
    var copyImage: (@MainActor (ClipboardItem, NSImage) -> Void)?
    /// Save Image on a picture: writes it to the Downloads folder.
    var saveImage: (@MainActor (ClipboardItem) -> Void)?
    /// Save Image As… (`⌥` alternate): asks where to save the picture via `NSSavePanel`.
    var saveImageAs: (@MainActor (ClipboardItem) -> Void)?
    /// Native macOS Share sheet (`NSSharingServicePicker`), strictly gated off on secrets/covered/pending clips.
    var share: (@MainActor (ClipboardItem, NSView) -> Void)?
    /// Whether QR/barcode menu actions may be read and shown for a clip.
    var barcodesAllowed: (@MainActor (ClipboardItem) -> Bool)?
    /// Live lock, collection-lock, and cover check evaluated when lazy submenus open or async rows insert.
    var allowsLiveMenuContent: (@MainActor (ClipboardItem) -> Bool)?
    /// ModelContainer used to read & decrypt barcode image bytes completely off the main thread.
    var barcodeContainer: ModelContainer?
    /// Decrypted image bytes for on-demand QR/barcode menu detection (nil while locked, concealed, or pending).
    var imageBytesForBarcodes: (@MainActor (ClipboardItem) -> Data?)?
    /// Opens a safe URL resolved from a clip or QR code.
    var openURL: (@MainActor (URL) -> Void)?
    /// Moves a clip to a collection; `nil` takes it out of all of them.
    var moveToCollection: (@MainActor (ClipboardItem, UUID?) -> Void)?
    /// New Collection… from a card's menu: asks for a name, then files the clip, or the selection it is part of, in
    /// the new collection as one Undo step.
    var newCollection: (@MainActor (ClipboardItem) -> Void)?
    /// Whether Pin on this card pins (true) or unpins: for a selection it pins unless every clip is pinned.
    var willPin: (@MainActor (ClipboardItem) -> Bool)?
    /// What Mark as Sensitive does for this card and the selection it is part of.
    var sensitivityPlan: (@MainActor (ClipboardItem) -> ShelfBulk.SensitivityPlan)?
    /// When this card is part of a multi-selection, what Show / Hide Again does for the whole selection.
    var bulkRevealPlan: (@MainActor (ClipboardItem) -> ShelfBulk.RevealPlan?)?
    /// Shows (true) or hides the whole multi-selection containing this card.
    var bulkSetRevealed: (@MainActor (ClipboardItem, Bool) -> Void)?
    /// The clips the card's menu acts on: the selection it is part of, or the card's own.
    var menuTargets: (@MainActor (ClipboardItem) -> [ClipboardItem])?
    var canTreatAsSecret: (@MainActor (ClipboardItem) -> Bool)?
    /// Paste All and Paste One by One on the selection. Absent where a card cannot paste.
    var pasteAll: (@MainActor () -> Void)?
    var pasteOneByOne: (@MainActor () -> Void)?
    /// Marks a clip, or the selection it is part of, with a color; `nil` removes the mark (ADR 0015).
    var setMark: (@MainActor (ClipboardItem, ClipMark?) -> Void)?
    /// Asks to delete. The shelf shows the confirmation, so every path to a delete shares one alert.
    var delete: (@MainActor (ClipboardItem) -> Void)?
    /// A hidden clip was shown or hidden again, so the keyboard and the card agree.
    var revealChanged: (@MainActor (ClipboardItem, Bool) -> Void)?
    /// A secret clip was revealed or hidden again, keeping the shelf and Clip Details in sync.
    var secretRevealChanged: (@MainActor (ClipboardItem, Bool) -> Void)?
    /// Toggles multi-select state of this clip (offered in ⌘K while searching or multi-selecting, MS-2).
    var toggleSelection: (@MainActor (ClipboardItem) -> Void)?
    /// Whether this card's menu should offer Select / Deselect (Mac search or active multi-select).
    var offersSelect: (@MainActor (ClipboardItem) -> Bool)?
}

extension EnvironmentValues {
    @Entry var cardActions = CardActions()
}
