// SPDX-License-Identifier: MIT

/// Verified SF Symbol names used by the Mac card context menu. Tested by `CardMenuSymbolResolutionTests`.
enum CardMenuSymbols {
    static let paste = "doc.on.clipboard"
    static let copy = "doc.on.doc"
    static let pasteAs = "text.insert"
    static let copyAs = "square.on.square.dashed"
    static let pasteAll = "text.append"
    static let pasteOneByOne = "square.stack.3d.up"
    static let show = "eye"
    static let hideAgain = "eye.slash"
    static let quickLook = "eye"
    static let showInFinder = "folder"
    static let openWith = "arrow.up.forward.app"
    static let saveImage = "square.and.arrow.down"
    static let decodeJWT = "curlybraces"
    static let aiActions = "sparkles"
    static let share = "square.and.arrow.up"
    static let pin = "pin"
    static let unpin = "pin.slash"
    static let moveToCollection = "folder.badge.plus"
    static let allCollections = "tray.full"
    static let newCollection = "plus"
    static let mark = "tag"
    static let rename = "pencil"
    static let edit = "square.and.pencil"
    static let editText = "character.cursor.ibeam"
    static let showDetails = "info.circle"
    static let pasteShortcut = "keyboard"
    static let shortcutTaken = "keyboard.badge.ellipsis"
    static let removeShortcut = "minus.circle"
    static let setExpiry = "clock"
    static let burnAfterPaste = "flame"
    static let removeExpiry = "clock.badge.xmark"
    static let privacy = "hand.raised"
    static let coverApp = "eye.slash.circle"
    static let treatAsSecret = "lock"
    static let notASecret = "lock.open"
    static let delete = "trash"
    static let asFile = "doc"
    static let textViewfinder = "text.viewfinder"
    static let pageTitle = "text.quote"
    static let previewImage = "photo"
    static let splitLines = "list.bullet"
    static let splitCells = "tablecells"
    static let qrLink = "safari"
    static let qrWifi = "wifi"

    static let all: [String] = [
        paste, copy, pasteAs, copyAs, pasteAll, pasteOneByOne, show, hideAgain, quickLook, showInFinder, openWith,
        saveImage, decodeJWT, aiActions, share, pin, unpin, moveToCollection, allCollections, newCollection, mark,
        rename, edit, editText, showDetails, pasteShortcut, shortcutTaken, removeShortcut, setExpiry, burnAfterPaste,
        removeExpiry, privacy, coverApp, treatAsSecret, notASecret, delete, asFile, textViewfinder, pageTitle,
        previewImage, splitLines, splitCells, qrLink, qrWifi
    ]
}
