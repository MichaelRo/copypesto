// SPDX-License-Identifier: MIT
// ax <bundle id> [depth] : prints the accessibility tree of every window, which is what VoiceOver has to work with.
import AppKit
import ApplicationServices

guard CommandLine.arguments.count > 1 else { fatalError("ax <bundle id> [depth]") }
let bundleID = CommandLine.arguments[1]
let deepest = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2]) ?? 40 : 40

func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var result: CFTypeRef?
    AXUIElementCopyAttributeValue(element, name as CFString, &result)
    return result
}

func text(_ element: AXUIElement, _ name: String) -> String? {
    switch value(element, name) {
    case let string as String: string.isEmpty ? nil : string
    case let number as NSNumber: number.stringValue
    default: nil
    }
}

func frame(_ element: AXUIElement) -> String {
    var origin = CGPoint.zero
    var size = CGSize.zero
    if let position = value(element, "AXPosition") { AXValueGetValue(position as! AXValue, .cgPoint, &origin) }
    if let extent = value(element, "AXSize") { AXValueGetValue(extent as! AXValue, .cgSize, &size) }
    return "[\(Int(origin.x)),\(Int(origin.y)) \(Int(size.width))x\(Int(size.height))]"
}

func dump(_ element: AXUIElement, depth: Int = 0) {
    guard depth <= deepest else { return }
    var line = String(repeating: "  ", count: depth) + (text(element, "AXRole") ?? "?")
    if let subrole = text(element, "AXSubrole") { line += "/" + subrole }
    for (mark, name) in [
        ("title", "AXTitle"), ("label", "AXDescription"), ("value", "AXValue"), ("help", "AXHelp"), (
            "id",
            "AXIdentifier"
        )
    ] {
        if let found = text(element, name) { line += " \(mark)=\"\(found.prefix(160))\"" }
    }
    if let linked = value(element, "AXTitleUIElement"), CFGetTypeID(linked) == AXUIElementGetTypeID() {
        let name = linked as! AXUIElement
        if let found = text(name, "AXValue") ?? text(name, "AXTitle") ?? text(name, "AXDescription") {
            line += " linked=\"\(found.prefix(160))\""
        }
    }
    if text(element, "AXEnabled") == "0" { line += " DISABLED" }
    if text(element, "AXFocused") == "1" { line += " FOCUSED" }
    if text(element, "AXSelected") == "1" { line += " SELECTED" }
    print((line + " " + frame(element)).replacingOccurrences(of: "\n", with: "⏎"))
    for child in value(element, "AXChildren") as? [AXUIElement] ?? [] {
        dump(child, depth: depth + 1)
    }
}

guard AXIsProcessTrusted() else {
    print("This process may not use Accessibility.")
    exit(1)
}

guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
    print("\(bundleID) is not running.")
    exit(1)
}

let root = AXUIElementCreateApplication(app.processIdentifier)
AXUIElementSetMessagingTimeout(root, 5)
for window in value(root, "AXWindows") as? [AXUIElement] ?? [] {
    dump(window)
}
