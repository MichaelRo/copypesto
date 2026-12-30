// SPDX-License-Identifier: MIT
import Foundation

extension SensitiveContentDetector {
    static func lineMayMatchSecret(_ line: Substring, checkStructured: Bool) -> Bool {
        let bytes = line.utf8
        guard bytes.count >= (checkStructured ? 5 : 8) else { return false }
        var hasColonOrEquals = false
        var firstNonSpace: UInt8 = 0
        var hasInternalSpace = false
        var seenNonSpace = false
        var trailingSpace = false
        for byte in bytes {
            if byte == 32 || byte == 9 {
                if seenNonSpace { trailingSpace = true }
                continue
            }
            if !seenNonSpace {
                firstNonSpace = byte
                seenNonSpace = true
            } else if trailingSpace {
                hasInternalSpace = true
            }
            if byte == 58 || byte == 61 { hasColonOrEquals = true }
        }
        if firstNonSpace == 36 { return true } // `$2a$` / `$argon2` password hash
        if checkStructured, hasColonOrEquals { return true }
        if !hasInternalSpace, tokenMayMatchSecret(line.drop(while: { $0 == " " || $0 == "\t" })) {
            return true
        }
        return false
    }

    static func tokenMayMatchSecret(_ token: Substring) -> Bool {
        let bytes = token.utf8
        let count = bytes.count
        guard count >= 8 else { return false }
        let first = bytes[bytes.startIndex]
        if first == 36 { return true } // `$2a$`, `$2b$`, `$2y$`, `$argon2`
        if first == 101 { // `eyJ` JWT (min 8 bytes already checked above)
            let idx1 = bytes.index(after: bytes.startIndex)
            let idx2 = bytes.index(after: idx1)
            if bytes[idx1] == 121, bytes[idx2] == 74 { return true }
        }
        if hasKnownSecretStartByte(first), oauthPrefixCandidate(bytes) { return true }
        var allKeyChars = true
        for byte in bytes {
            if byte == 58 || byte == 61 { return true } // inline `password:x` or `api_key=x`
            if allKeyChars {
                let isAZ = (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
                let isDigit = byte >= 48 && byte <= 57
                if !isAZ, !isDigit, byte != 95, byte != 45 { allKeyChars = false }
            }
        }
        return count >= 32 && allKeyChars
    }

    @inline(__always)
    private static func hasKnownSecretStartByte(_ byte: UInt8) -> Bool {
        switch byte {
        case 65, 83, 100, 103, 104, 108, 110, 115, 120, 121: true
        default: false
        }
    }

    private static func oauthPrefixCandidate(_ bytes: Substring.UTF8View) -> Bool {
        guard bytes.count >= 13 else { return false }
        let idx0 = bytes.startIndex
        let idx1 = bytes.index(after: idx0)
        let idx2 = bytes.index(after: idx1)
        let b0 = bytes[idx0], b1 = bytes[idx1], b2 = bytes[idx2]
        switch b0 {
        case 65: return (b1 == 75 && b2 == 73) || (b1 == 83 && b2 == 73) // AKI / ASI
        case 83: return b1 == 71 && b2 == 46 // SG.
        case 100: return b1 == 111 && b2 == 112 // dop
        case 103: return b1 == 104 || b1 == 105 || b1 == 108 // gh / gi / gl
        case 104: return b1 == 102 && b2 == 95 // hf_
        case 108: return b1 == 105 && b2 == 110 // lin
        case 110: return b1 == 112 && b2 == 109 // npm
        case 115: return (b1 == 107 && (b2 == 45 || b2 == 95)) || (b1 == 104 && b2 == 112) // sk- / sk_ / shp
        case 120: return (b1 == 111 && b2 == 120) || (b1 == 97 && b2 == 112) // xox / xap
        case 121: return b1 == 97 && b2 == 50 // ya2
        default: return false
        }
    }
}
