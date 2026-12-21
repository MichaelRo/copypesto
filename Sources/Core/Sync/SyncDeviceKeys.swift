// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// What one Mac signs with and is paired with. The private halves never leave this Mac; the public halves go in its
/// device record so the others can check its signatures and seal a key to it. On OS 26+, companion ML-DSA-65 and
/// X-Wing keys provide post-quantum hybrid signatures and key encapsulation.
public struct SyncDeviceKeys: Sendable {
    public let signing: Curve25519.Signing.PrivateKey
    public let agreement: Curve25519.KeyAgreement.PrivateKey
    public let pqSigning: MLDSA65PrivateKeyBox?
    public let pqAgreement: XWingPrivateKeyBox?

    public init(
        signing: Curve25519.Signing.PrivateKey,
        agreement: Curve25519.KeyAgreement.PrivateKey,
        pqSigning: MLDSA65PrivateKeyBox? = nil,
        pqAgreement: XWingPrivateKeyBox? = nil
    ) {
        self.signing = signing
        self.agreement = agreement
        self.pqSigning = pqSigning
        self.pqAgreement = pqAgreement
    }

    public static func generate(includePostQuantum: Bool = PostQuantumSupport.isAvailable) -> SyncDeviceKeys {
        let classicalSigning = Curve25519.Signing.PrivateKey()
        let classicalAgreement = Curve25519.KeyAgreement.PrivateKey()
        if includePostQuantum, #available(macOS 26.0, iOS 26.0, *),
           let pqSigning = try? MLDSA65PrivateKeyBox(),
           let pqAgreement = try? XWingPrivateKeyBox()
        {
            return SyncDeviceKeys(
                signing: classicalSigning,
                agreement: classicalAgreement,
                pqSigning: pqSigning,
                pqAgreement: pqAgreement
            )
        }
        return SyncDeviceKeys(signing: classicalSigning, agreement: classicalAgreement)
    }

    public var hasPostQuantumSigning: Bool {
        pqSigning != nil
    }

    public var hasPostQuantumAgreement: Bool {
        pqAgreement != nil
    }

    public var publicKeys: SyncDevicePublicKeys {
        SyncDevicePublicKeys(
            signing: Data(signing.publicKey.rawRepresentation),
            agreement: Data(agreement.publicKey.rawRepresentation),
            pqSigning: pqSigning?.publicKeyBytes,
            pqAgreement: pqAgreement?.publicKeyBytes
        )
    }

    /// 64 bytes, for the this-device Keychain item.
    public var rawRepresentation: Data {
        signing.rawRepresentation + agreement.rawRepresentation
    }

    private static let pqMagic = Data("PSTPQK1\0".utf8)

    public var pqRawRepresentation: Data? {
        guard let pqSigning, let pqAgreement else { return nil }
        var out = Self.pqMagic
        out.appendLengthPrefixed(pqSigning.integrityCheckedRepresentation)
        out.appendLengthPrefixed(pqAgreement.integrityCheckedRepresentation)
        return out
    }

    public init(rawRepresentation: Data) throws {
        guard rawRepresentation.count == 64 else { throw SyncError.malformed("device keys") }
        signing = try Curve25519.Signing.PrivateKey(rawRepresentation: rawRepresentation.prefix(32))
        agreement = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: rawRepresentation.suffix(32))
        pqSigning = nil
        pqAgreement = nil
    }

    public func withPostQuantum(rawRepresentation data: Data) throws -> SyncDeviceKeys {
        guard #available(macOS 26.0, iOS 26.0, *) else { return self }
        var reader = ByteReader(data)
        guard try reader.bytes(Self.pqMagic.count) == Self.pqMagic else {
            throw SyncError.malformed("pq device keys")
        }
        let sigLength = try Int(reader.u32())
        guard sigLength > 0, sigLength <= 65_536 else { throw SyncError.malformed("pq signing key") }
        let sigBytes = try reader.bytes(sigLength)
        let kemLength = try Int(reader.u32())
        guard kemLength > 0, kemLength <= 65_536 else { throw SyncError.malformed("pq agreement key") }
        let kemBytes = try reader.bytes(kemLength)
        guard reader.isAtEnd else { throw SyncError.malformed("pq trailing bytes") }
        return try SyncDeviceKeys(
            signing: signing,
            agreement: agreement,
            pqSigning: MLDSA65PrivateKeyBox(integrityCheckedRepresentation: sigBytes),
            pqAgreement: XWingPrivateKeyBox(integrityCheckedRepresentation: kemBytes)
        )
    }

    func signHybrid(_ data: Data, context: String) throws -> (classical: Data, pq: Data?) {
        let payload = Data(data)
        let classical = try signing.signature(for: payload)
        guard let pqSigning else { return (classical, nil) }
        let domain = Data("pesto.sync.mldsa65.v1.\(context)".utf8)
        let pq = try pqSigning.signature(for: payload, context: domain)
        return (classical, pq)
    }
}

public struct SyncDevicePublicKeys: Codable, Equatable, Sendable {
    public var signing: Data
    public var agreement: Data
    public var pqSigning: Data?
    public var pqAgreement: Data?

    public init(
        signing: Data, agreement: Data, pqSigning: Data? = nil, pqAgreement: Data? = nil
    ) {
        self.signing = signing
        self.agreement = agreement
        self.pqSigning = pqSigning
        self.pqAgreement = pqAgreement
    }

    /// Names a signer in a manifest without carrying the key.
    public var keyID: String {
        Data(SHA256.hash(data: signing)).hexString
    }

    var pairingKeyMaterial: Data {
        guard pqSigning != nil || pqAgreement != nil else { return signing + agreement }
        var out = Data("pesto.pair.keys.v2".utf8)
        out.appendLengthPrefixed(signing)
        out.appendLengthPrefixed(agreement)
        out.appendLengthPrefixed(pqSigning ?? Data())
        out.appendLengthPrefixed(pqAgreement ?? Data())
        return out
    }

    public func signingKey() throws -> Curve25519.Signing.PublicKey {
        try Curve25519.Signing.PublicKey(rawRepresentation: signing)
    }

    func validatePostQuantumKeys() throws {
        guard (pqSigning == nil) == (pqAgreement == nil) else {
            throw SyncError.malformed("pq keys")
        }
        if let pqSigning {
            guard pqSigning.count == PostQuantumSupport.mldsa65PublicKeyBytes else {
                throw SyncError.malformed("pq signing key")
            }
            if PostQuantumSupport.isAvailable {
                try PostQuantumSupport.validateMLDSA65PublicKey(pqSigning)
            }
        }
        if let pqAgreement {
            guard pqAgreement.count == PostQuantumSupport.xWingPublicKeyBytes else {
                throw SyncError.malformed("pq agreement key")
            }
            if PostQuantumSupport.isAvailable {
                try PostQuantumSupport.validateXWingPublicKey(pqAgreement)
            }
        }
    }

    func verifyHybrid(
        classical: Data,
        pq: Data?,
        over message: Data,
        context: String,
        enforcePostQuantum: Bool = PostQuantumSupport.isAvailable
    ) throws {
        let payload = Data(message)
        guard let key = try? signingKey(), key.isValidSignature(Data(classical), for: payload) else {
            throw SyncError.badSignature
        }
        if enforcePostQuantum, let pqSigning {
            guard let pq else { throw SyncError.downgradeRefused }
            let domain = Data("pesto.sync.mldsa65.v1.\(context)".utf8)
            let valid = (try? PostQuantumSupport.verifyMLDSA65Signature(
                pq, for: payload, context: domain, publicKey: pqSigning
            )) ?? false
            guard valid else { throw SyncError.badSignature }
        }
    }

    /// Enforces the per-epoch device key pin (ADR 0018): once a peer is pinned in the current epoch, swapping its
    /// classical keys or stripping/replacing its post-quantum keys is rejected. Upgrading from classical-only (`nil`)
    /// to
    /// post-quantum (`non-nil`) while preserving the classical keys remains allowed.
    public func enforcingPostQuantumPin(from pinned: SyncDevicePublicKeys) -> SyncDevicePublicKeys {
        let classicalChanged = signing != pinned.signing || agreement != pinned.agreement
        let signingChanged = pinned.pqSigning != nil && pqSigning != pinned.pqSigning
        let agreementChanged = pinned.pqAgreement != nil && pqAgreement != pinned.pqAgreement
        return (classicalChanged || signingChanged || agreementChanged) ? pinned : self
    }
}

/// The signers a Mac accepts: the devices enrolled in the sync group, by key id.
public struct SyncTrust: Sendable, Equatable {
    public var signers: [String: SyncDevicePublicKeys]
    /// Which key belongs to which enrolled Mac, so one enrolled Mac cannot write into another's log. A device that is
    /// not named (the vault's creator after it left) is checked against the signers alone.
    public var deviceKeyIDs: [String: String]

    public init(_ keys: [SyncDevicePublicKeys] = [], devices: [String: String] = [:]) {
        signers = Dictionary(keys.map { ($0.keyID, $0) }, uniquingKeysWith: { first, _ in first })
        deviceKeyIDs = devices
    }

    public mutating func add(_ keys: SyncDevicePublicKeys) {
        signers[keys.keyID] = keys
    }

    func verify(
        _ signature: Data,
        pqSignature: Data? = nil,
        over message: Data,
        context: String = "manifest",
        signerID: String,
        deviceID: String? = nil,
        enforcePostQuantum: Bool = PostQuantumSupport.isAvailable
    ) throws {
        if let deviceID, let bound = deviceKeyIDs[deviceID], bound != signerID { throw SyncError.badSignature }
        guard let keys = signers[signerID] else { throw SyncError.unknownSigner }
        try keys.verifyHybrid(
            classical: signature, pq: pqSignature, over: message, context: context,
            enforcePostQuantum: enforcePostQuantum
        )
    }
}
