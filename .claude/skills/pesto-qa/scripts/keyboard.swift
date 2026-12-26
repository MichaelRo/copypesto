// SPDX-License-Identifier: MIT
// keyboard <input source id> : switches the virtual Mac's keyboard, for example com.apple.keylayout.Hebrew or .US
import Carbon

func text(_ source: TISInputSource) -> String {
    Unmanaged<CFString>.fromOpaque(TISGetInputSourceProperty(source, kTISPropertyInputSourceID))
        .takeUnretainedValue() as String
}

guard CommandLine.arguments.count == 2 else { fatalError("keyboard <input source id>") }
let wanted = CommandLine.arguments[1]
let sources = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
for source in sources where text(source) == wanted {
    TISEnableInputSource(source)
    TISSelectInputSource(source)
}

print(text(TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()))
