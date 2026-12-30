// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// A sealed app-group file: the format's magic and version, then the encoded value (Binary Plist in v2, JSON in v1)
/// sealed with AES-GCM-256 (nonce, ciphertext, tag). The header and the purpose string are the associated data, so a
/// file of another purpose or version, or a changed byte anywhere, does not open.
public enum SealedFileEnvelope {
    private static let sealedOverhead = 12 + 16

    public static func seal(_ value: some Encodable, as format: SealedFileFormat, with key: SymmetricKey) throws
    -> Data {
        var header = format.header
        var purpose = format.purpose
        var plaintext: Data
        if format.version >= 2 {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            plaintext = try encoder.encode(value)
            // Binary plist encodes any string containing a non-ASCII scalar as UTF-16BE (2x ASCII length); fall back
            // to v1 UTF-8 JSON when a valid EncodedText-budgeted set crosses maxFileBytes so sealing never fails.
            if plaintext.count + header.count + sealedOverhead > format.maxFileBytes,
               let legacyHeader = format.legacyHeader, let legacyPurpose = format.legacyPurpose
            {
                let jsonEncoder = JSONEncoder()
                jsonEncoder.outputFormatting = [.withoutEscapingSlashes]
                plaintext = try jsonEncoder.encode(value)
                header = legacyHeader
                purpose = legacyPurpose
            }
        } else {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.withoutEscapingSlashes]
            plaintext = try encoder.encode(value)
        }
        guard plaintext.count + header.count + sealedOverhead <= format.maxFileBytes else {
            throw SealedFileError.tooLarge
        }
        let sealed = try AES.GCM.seal(plaintext, using: key, authenticating: header + purpose)
        guard let combined = sealed.combined else { throw SealedFileError.damaged }
        return header + Data(combined)
    }

    public static func open<Value: Decodable>(
        _: Value.Type, from data: Data, as format: SealedFileFormat, with key: SymmetricKey
    ) throws
    -> Value {
        let header: Data
        let purpose: Data
        let usesBinaryPlist: Bool
        if data.count > format.header.count + sealedOverhead, data.prefix(format.header.count) == format.header {
            header = format.header
            purpose = format.purpose
            usesBinaryPlist = format.version >= 2
        } else if let legacyHeader = format.legacyHeader, let legacyPurpose = format.legacyPurpose,
                  let legacyVersion = format.legacyVersion,
                  data.count > legacyHeader.count + sealedOverhead, data.prefix(legacyHeader.count) == legacyHeader
        {
            header = legacyHeader
            purpose = legacyPurpose
            usesBinaryPlist = legacyVersion >= 2
        } else {
            throw SealedFileError.damaged
        }
        let nonceStart = data.index(data.startIndex, offsetBy: header.count)
        let cipherStart = data.index(nonceStart, offsetBy: 12)
        let tagStart = data.index(data.endIndex, offsetBy: -16)
        let plaintext: Data
        do {
            // Slice nonce, ciphertext and tag in place without copying the 3 MB payload buffer twice (K2).
            let nonce = try AES.GCM.Nonce(data: data[nonceStart..<cipherStart])
            let box = try AES.GCM.SealedBox(
                nonce: nonce,
                ciphertext: data[cipherStart..<tagStart],
                tag: data[tagStart..<data.endIndex]
            )
            plaintext = try AES.GCM.open(box, using: key, authenticating: header + purpose)
        } catch {
            throw SealedFileError.wrongKey
        }
        do {
            if usesBinaryPlist {
                return try PropertyListDecoder().decode(Value.self, from: plaintext)
            }
            return try JSONDecoder().decode(Value.self, from: plaintext)
        } catch {
            throw SealedFileError.damaged
        }
    }
}
