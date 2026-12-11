// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// Which side of a pairing shows the code (ADR 0121): a device in the group that can give the key, or one that needs
/// it.
public enum SyncPairingRole: UInt8, Sendable {
    case approve = 1
    case join = 2
}

/// A one-time pairing code (ADR 0121), shown as a QR code and scanned inside Pesto. It carries the vault, the shower's
/// device id and a fingerprint of its public keys, and a random secret that authenticates the one artifact the other
/// side writes into the untrusted folder. It never carries a key. The secret lives only in memory, on both devices.
public struct SyncPairingOffer: Equatable, Sendable {
    public enum ParseError: Error, Equatable, Sendable {
        case notPesto
        case newerVersion
        case malformed
    }

    public static let prefix = "PESTO-PAIR:1:"
    public static let lifetime: TimeInterval = 5 * 60
    static let maxDeviceIDBytes = 64
    private static let fixedBytes = 1 + 1 + 16 + 32 + 32 + 4 + 1

    public let role: SyncPairingRole
    public let vaultID: Data
    public let deviceID: String
    public let fingerprint: Data
    public let secret: Data
    /// A hint for the scanner; the device that shows the code judges expiry on its own clock.
    public let expiresAt: Date

    public static func make(
        role: SyncPairingRole, vaultID: Data, deviceID: String, keys: SyncDevicePublicKeys, now: Date
    )
    -> SyncPairingOffer {
        let secret = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        let expiry = Date(timeIntervalSince1970: (now.timeIntervalSince1970 + lifetime).rounded(.down))
        var shownID = deviceID
        while shownID.utf8.count > maxDeviceIDBytes {
            shownID.removeLast()
        }
        return SyncPairingOffer(
            role: role, vaultID: vaultID, deviceID: shownID,
            fingerprint: SyncPairingTag.fingerprint(of: keys), secret: secret, expiresAt: expiry
        )
    }

    public var payload: String {
        var raw = Data([1, role.rawValue])
        raw.append(vaultID)
        raw.append(fingerprint)
        raw.append(secret)
        raw.appendBigEndian(UInt32(clamping: Int(expiresAt.timeIntervalSince1970)))
        let id = Data(deviceID.utf8)
        raw.append(UInt8(id.count))
        raw.append(id)
        return Self.encode(raw)
    }

    public static func parse(_ text: String) throws -> SyncPairingOffer {
        guard text.hasPrefix("PESTO-PAIR:") else { throw ParseError.notPesto }
        guard text.hasPrefix(prefix) else { throw ParseError.newerVersion }
        guard let raw = rawBytes(of: text), raw.count >= fixedBytes, raw[0] == 1,
              let role = SyncPairingRole(rawValue: raw[1]) else { throw ParseError.malformed }
        let idLength = Int(raw[fixedBytes - 1])
        guard idLength > 0, idLength <= maxDeviceIDBytes, raw.count == fixedBytes + idLength,
              let deviceID = String(data: raw.suffix(idLength), encoding: .utf8),
              SyncDeviceID.isValid(deviceID) else { throw ParseError.malformed }
        let expiry = raw[82..<86].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        return SyncPairingOffer(
            role: role, vaultID: Data(raw[2..<18]), deviceID: deviceID, fingerprint: Data(raw[18..<50]),
            secret: Data(raw[50..<82]), expiresAt: Date(timeIntervalSince1970: TimeInterval(expiry))
        )
    }

    static func encode(_ raw: Data) -> String {
        prefix + raw.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// The decoded bytes of a payload, or nil; at most 256 characters are read.
    static func rawBytes(of text: String) -> Data? {
        guard text.hasPrefix(prefix), text.utf8.count <= 256 else { return nil }
        var body = String(text.dropFirst(prefix.count))
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        guard !body.contains("=") else { return nil }
        body += String(repeating: "=", count: (4 - body.count % 4) % 4)
        return Data(base64Encoded: body)
    }
}
