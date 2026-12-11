// SPDX-License-Identifier: MIT
import Foundation

/// A device id read from the untrusted folder or a scanned code becomes a path component of the folder, so only a
/// plain name is accepted: a letter or digit, then letters, digits, `-` and `_`, at most 64 bytes. A real id is a UUID.
public enum SyncDeviceID {
    public static func isValid(_ id: String) -> Bool {
        guard let first = id.unicodeScalars.first, id.utf8.count <= 64, isPlain(first), first != "-",
              first != "_" else { return false }
        return id.unicodeScalars.allSatisfy(isPlain)
    }

    private static func isPlain(_ scalar: Unicode.Scalar) -> Bool {
        scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_")
    }
}
