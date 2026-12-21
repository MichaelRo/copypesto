// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// `vault-<epoch>.pestosync`: written once by the Mac that makes the sync group (or that resets it), never rewritten.
/// It names the group (a random vault id) and its epoch, holds a check value of the sync key so a Mac can tell it has
/// the right key without anything in the folder opening, and is self-signed by its creator's device keys (nothing
/// checks that the creator was previously enrolled; `SyncGroupManager.open` accepts only canonical
/// `vault-<epoch>.pestosync` files whose epoch matches the filename).
public struct SyncVault: Equatable, Sendable {
    public static let magic = Data("PSTOSYNC".utf8)
    public static let version: UInt16 = 1
    public static let v2Version: UInt16 = 2

    public let vaultID: Data
    public let epoch: UInt32
    public let checkValue: Data
    public let creator: SyncDevicePublicKeys

    public static func fileName(epoch: UInt32) -> String {
        "vault-\(epoch).pestosync"
    }

    public static func create(
        vaultID: Data = Data((0..<16).map { _ in UInt8.random(in: 0...255) }),
        epoch: UInt32 = 1, syncKey: SyncKey, creator: SyncDeviceKeys
    )
        -> SyncVault
    {
        SyncVault(
            vaultID: vaultID, epoch: epoch, checkValue: syncKey.mac("pesto.sync.check.v1", vaultID, epochBytes(epoch)),
            creator: creator.publicKeys
        )
    }

    public func serialized(signedBy keys: SyncDeviceKeys) throws -> Data {
        let body = bodyBytes
        let sigs = try keys.signHybrid(body, context: "vault")
        if let pqSig = sigs.pq, creator.pqSigning != nil, creator.pqAgreement != nil {
            var out = body + sigs.classical
            out.appendLengthPrefixed(pqSig)
            return out
        }
        return body + sigs.classical
    }

    private var wireVersion: UInt16 {
        (creator.pqSigning != nil && creator.pqAgreement != nil) ? Self.v2Version : Self.version
    }

    private var bodyBytes: Data {
        var out = Self.magic
        out.appendBigEndian(wireVersion)
        out.append(vaultID)
        out.appendBigEndian(epoch)
        out.append(checkValue)
        out.append(creator.signing)
        out.append(creator.agreement)
        if wireVersion == Self.v2Version {
            out.appendLengthPrefixed(creator.pqSigning ?? Data())
            out.appendLengthPrefixed(creator.pqAgreement ?? Data())
        }
        return out
    }

    /// Reads a vault file and checks its signature against the key it names; the caller decides whether that creator
    /// is one it trusts.
    public static func parse(_ data: Data, enforcePostQuantum: Bool = PostQuantumSupport.isAvailable) throws
        -> SyncVault
    {
        var reader = ByteReader(data)
        guard try reader.bytes(magic.count) == magic else { throw SyncError.malformed("not a vault") }
        let fileVersion = try UInt16(reader.bytes(2).reduce(0) { $0 << 8 | Int($1) })
        guard fileVersion == version || fileVersion == v2Version else {
            throw SyncError.unsupportedVersion
        }
        let vaultID = try reader.bytes(16)
        let epoch = try reader.u32()
        let check = try reader.bytes(32)
        let signing = try reader.bytes(32)
        let agreement = try reader.bytes(32)
        let pqSigning: Data?
        let pqAgreement: Data?
        if fileVersion == v2Version {
            let pqSigLen = try Int(reader.u32())
            guard pqSigLen == PostQuantumSupport.mldsa65PublicKeyBytes else {
                throw SyncError.malformed("vault pq signing key")
            }
            pqSigning = try reader.bytes(pqSigLen)
            let pqKemLen = try Int(reader.u32())
            guard pqKemLen == PostQuantumSupport.xWingPublicKeyBytes else {
                throw SyncError.malformed("vault pq agreement key")
            }
            pqAgreement = try reader.bytes(pqKemLen)
        } else {
            pqSigning = nil
            pqAgreement = nil
        }
        let creator = SyncDevicePublicKeys(
            signing: signing, agreement: agreement, pqSigning: pqSigning, pqAgreement: pqAgreement
        )
        try creator.validatePostQuantumKeys()
        let signature = try reader.bytes(64)
        let pqSignature: Data?
        if fileVersion == v2Version {
            let len = try Int(reader.u32())
            guard len == PostQuantumSupport.mldsa65SignatureBytes else {
                throw SyncError.malformed("vault pq signature")
            }
            pqSignature = try reader.bytes(len)
        } else {
            pqSignature = nil
        }
        guard reader.isAtEnd else { throw SyncError.malformed("trailing bytes") }
        let vault = SyncVault(vaultID: vaultID, epoch: epoch, checkValue: check, creator: creator)
        try creator.verifyHybrid(
            classical: signature,
            pq: pqSignature,
            over: vault.bodyBytes,
            context: "vault",
            enforcePostQuantum: enforcePostQuantum
        )
        return vault
    }

    public func accepts(_ key: SyncKey) -> Bool {
        key.mac("pesto.sync.check.v1", vaultID, Self.epochBytes(epoch)) == checkValue
    }

    private static func epochBytes(_ epoch: UInt32) -> Data {
        var out = Data()
        out.appendBigEndian(epoch)
        return out
    }
}
