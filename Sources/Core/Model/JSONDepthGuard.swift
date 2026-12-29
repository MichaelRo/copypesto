// SPDX-License-Identifier: MIT
import Foundation

/// Guards `JSONSerialization.jsonObject` against stack-overflow crashes (`SIGBUS`) on adversarially deep JSON nesting
/// (e.g. 500+ nested arrays/objects) via a single zero-allocation O(n) byte scan before parsing.
public enum JSONDepthGuard {
    public static let defaultMaxDepth = 64

    /// True when JSON container nesting (`{` / `[` outside strings) never exceeds `maxDepth` and never goes negative.
    public static func isWithinLimit(_ data: Data, maxDepth: Int = defaultMaxDepth) -> Bool {
        data.withUnsafeBytes { raw in
            guard let bytes = raw.bindMemory(to: UInt8.self).baseAddress else { return true }
            return checkBytes(bytes, count: raw.count, maxDepth: maxDepth)
        }
    }

    public static func isWithinLimit(_ text: String, maxDepth: Int = defaultMaxDepth) -> Bool {
        var depth = 0
        var inString = false
        var escaped = false
        for byte in text.utf8
            where !step(byte: byte, depth: &depth, inString: &inString, escaped: &escaped, maxDepth: maxDepth)
        {
            return false
        }
        return true
    }

    /// Parses JSON with `JSONSerialization` only after verifying nesting depth stays within `maxDepth`.
    public static func jsonObject(
        with data: Data,
        options: JSONSerialization.ReadingOptions = [],
        maxDepth: Int = defaultMaxDepth
    ) throws
    -> Any {
        guard isWithinLimit(data, maxDepth: maxDepth) else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        return try JSONSerialization.jsonObject(with: data, options: options)
    }

    private static let curlyDoubleQuotes: Set<Unicode.Scalar> = [
        "\u{201C}", "\u{201D}", "\u{201E}", "\u{201F}"
    ]

    /// Attempts strict RFC 8259 JSON parsing first; only when strict parsing fails and `trimmed` is a `{...}`/`[...]`
    /// container containing typographic double quotes (`“”„‟`), replaces those 4 scalars with ASCII `"` and validates
    /// via `jsonObject(with:)`. Never mutates stored clipboard bytes or normalizes single quotes.
    public static func parseLenientJSON(
        _ trimmed: String,
        maxBytes: Int = 100_000,
        maxDepth: Int = defaultMaxDepth
    )
    -> (object: Any, normalized: String)? {
        guard let first = trimmed.first, let last = trimmed.last,
              (first == "{" && last == "}") || (first == "[" && last == "]"),
              trimmed.utf8.count <= maxBytes, trimmed.count > 2 else { return nil }
        if let strict = try? jsonObject(with: Data(trimmed.utf8), maxDepth: maxDepth) {
            return (strict, trimmed)
        }
        guard trimmed.unicodeScalars.contains(where: { curlyDoubleQuotes.contains($0) }) else { return nil }
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(trimmed.unicodeScalars.count)
        for scalar in trimmed.unicodeScalars {
            if curlyDoubleQuotes.contains(scalar) {
                scalars.append("\"")
            } else {
                scalars.append(scalar)
            }
        }
        let normalized = String(scalars)
        guard let parsed = try? jsonObject(with: Data(normalized.utf8), maxDepth: maxDepth) else { return nil }
        return (parsed, normalized)
    }

    private static func checkBytes(_ bytes: UnsafePointer<UInt8>, count: Int, maxDepth: Int) -> Bool {
        var depth = 0
        var inString = false
        var escaped = false
        for index in 0..<count
            where !step(byte: bytes[index], depth: &depth, inString: &inString, escaped: &escaped, maxDepth: maxDepth)
        {
            return false
        }
        return true
    }

    @inline(__always)
    private static func step(
        byte: UInt8,
        depth: inout Int,
        inString: inout Bool,
        escaped: inout Bool,
        maxDepth: Int
    )
    -> Bool {
        if inString {
            if escaped {
                escaped = false
            } else if byte == UInt8(ascii: "\\") {
                escaped = true
            } else if byte == UInt8(ascii: "\"") {
                inString = false
            }
            return true
        }
        switch byte {
        case UInt8(ascii: "\""):
            inString = true
        case UInt8(ascii: "{"), UInt8(ascii: "["):
            depth += 1
            if depth > maxDepth { return false }
        case UInt8(ascii: "}"), UInt8(ascii: "]"):
            depth -= 1
            if depth < 0 { return false }
        default:
            break
        }
        return true
    }
}
