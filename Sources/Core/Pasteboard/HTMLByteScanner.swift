// SPDX-License-Identifier: MIT
import Foundation

/// Finds where markup ends in the bytes of a copied HTML fragment, for the readers that turn one into text or a tree.
struct HTMLByteScanner {
    let bytes: [UInt8]

    /// The index of the `>` that ends the tag, skipping any inside a quoted attribute value.
    func endOfTag(from start: Int) -> Int? {
        var quote: UInt8?
        var cursor = start
        while cursor < bytes.count {
            let byte = bytes[cursor]
            if let open = quote {
                if byte == open { quote = nil }
            } else if byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'") {
                quote = byte
            } else if byte == UInt8(ascii: ">") {
                return cursor
            }
            cursor += 1
        }
        return nil
    }

    /// The index just after the `>` of the end tag of `name`, matched without regard to case in one forward pass.
    func findClosing(_ name: String, from start: Int) -> Int? {
        let pattern = Array("</\(name)".utf8)
        var cursor = start
        while cursor + pattern.count <= bytes.count {
            if bytes[cursor] == UInt8(ascii: "<"), matchesIgnoringCase(pattern, at: cursor) {
                let afterName = cursor + pattern.count
                if afterName == bytes.count { return nil }
                let boundary = bytes[afterName]
                guard boundary == UInt8(ascii: ">") || boundary == UInt8(ascii: "/") || Self.isSpace(boundary) else {
                    cursor = afterName
                    continue
                }
                guard let end = endOfTag(from: afterName) else { return nil }
                return end + 1
            }
            cursor += 1
        }
        return nil
    }

    func matches(_ literal: String, at position: Int) -> Bool {
        matches(Array(literal.utf8), at: position)
    }

    func find(_ literal: String, from start: Int) -> Int? {
        let pattern = Array(literal.utf8)
        var cursor = start
        while cursor + pattern.count <= bytes.count {
            if matches(pattern, at: cursor) { return cursor }
            cursor += 1
        }
        return nil
    }

    static func isSpace(_ byte: UInt8) -> Bool {
        byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r")
            || byte == UInt8(ascii: "\t") || byte == 0x0C
    }

    static func isASCIILetterOrDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
            || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
            || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
    }

    private func matches(_ pattern: [UInt8], at position: Int) -> Bool {
        guard position + pattern.count <= bytes.count else { return false }
        return pattern.indices.allSatisfy { bytes[position + $0] == pattern[$0] }
    }

    private func matchesIgnoringCase(_ pattern: [UInt8], at position: Int) -> Bool {
        pattern.indices.allSatisfy { lowercased(bytes[position + $0]) == pattern[$0] }
    }

    private func lowercased(_ byte: UInt8) -> UInt8 {
        (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte) ? byte + 32 : byte
    }
}
