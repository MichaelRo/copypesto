// SPDX-License-Identifier: MIT
import Foundation

/// The bounds of the quick-insert set (ADR 0051, widened by ADR 0113): a list an AutoFill extension or the keyboard
/// opens and draws well inside its memory limit. The set carries text; thumbnails sit beside it in sealed sidecar files
/// (`QuickInsertThumbStore`), so a picture never takes a clip's room.
public enum QuickInsertPolicy {
    public static let maxPinned = 100
    public static let maxSnippets = 100
    public static let maxRecent = 500
    /// The collections the person may choose for the keyboard and AutoFill, and the clips each carries (ADR 0062).
    public static let maxCollections = 12
    /// Stored in `Setting.keyboardCollections` when all eligible collections should appear until customized.
    public static let allCollectionsToken = "*"
    public static let maxCollectionClips = 60
    public static let maxCollectionNameCharacters = 40
    /// How many of a plain collection's newest members are put in its order, and how many of the newest clips a smart
    /// collection's rules are matched against: wider than the widget's, which shows eight (ADR 0076).
    public static let collectionScanLimit = 300
    public static let smartScanLimit = 300
    /// A longer clip is not offered: inserting a whole document into a text field is not what this is for.
    public static let maxEntryBytes = 32 * 1024
    /// What all the clips' text and fill-in values may take, text counted as it is encoded (`EncodedText`).
    public static let maxTotalBytes = 1024 * 1024
    /// A picture's recognized text is kept up to this much; past `maxRecognizedTextBytes` in all, a picture's is cut to
    /// `reducedRecognizedTextBytes` and never left out, so a picture is always found by what it shows.
    public static let maxPictureTextBytes = 8 * 1024
    public static let maxRecognizedTextBytes = 512 * 1024
    public static let reducedRecognizedTextBytes = 1024
    public static let maxPictures = 120
    /// What every clip's titles and source may take together, so a set of long names still seals under `maxFileBytes`.
    public static let maxMetadataBytes = 512 * 1024
    /// The apps' icons (ADR 0074), on top of the clips' budget so an icon never pushes a clip out.
    public static let maxAppIcons = 12
    public static let maxAppIconBytes = 48 * 1024
    public static let maxTitleCharacters = 120
    public static let maxSourceCharacters = 60
    public static let thumbnailMaxPixel = 240
    public static let maxThumbnailBytes = 24 * 1024
    /// Part of every thumbnail's revision, so a change to how thumbnails are made replaces the files already written.
    public static let thumbnailVersion = 1
    /// How many clips of each kind are looked at to find the ones that may be offered.
    public static let scanLimit = 800
    /// Above the fullest set the bounds allow: the text, recognized text and titles budgets beside every entry's own
    /// fields (`QuickInsertEncodedSizeTests`).
    public static let maxFileBytes = 3 * 1024 * 1024
    /// How long the app waits after a change to the history before it writes the set again.
    public static let rewriteDelay: Duration = .seconds(1)
}
