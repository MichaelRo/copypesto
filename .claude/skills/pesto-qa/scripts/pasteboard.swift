// SPDX-License-Identifier: MIT
// For the virtual Mac only.
//   pasteboard text <text> [marker type...]   copies text, with empty marker types such as
//   org.nspasteboard.ConcealedType
//   pasteboard file <path>                    copies a file, as Finder does
//   pasteboard show                           change count, types and the first 60 characters
import AppKit

let words = Array(CommandLine.arguments.dropFirst())
let board = NSPasteboard.general

switch words.first {
case "text" where words.count > 1:
    let item = NSPasteboardItem()
    item.setString(words[1], forType: .string)
    for type in words.dropFirst(2) {
        item.setData(Data(), forType: .init(type))
    }
    board.clearContents()
    board.writeObjects([item])
case "file" where words.count > 1:
    board.clearContents()
    board.writeObjects([NSURL(fileURLWithPath: words[1])])
case "show":
    print(board.types?.map(\.rawValue) ?? [], (board.string(forType: .string) ?? "").prefix(60))
default:
    print("pasteboard text <text> [marker type...] | file <path> | show")
    exit(2)
}

print("change count", board.changeCount)
