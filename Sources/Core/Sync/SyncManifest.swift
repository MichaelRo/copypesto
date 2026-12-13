// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// The last chunk of a segment: who wrote it, which records it holds, a digest of the chunks before it, the hash of the
/// manifest of the segment before it (a chain per device) and a signature by the device, so one Mac cannot forge
/// another's records and a provider cannot reorder, drop or replay a segment unnoticed.
public struct SyncManifest: Codable, Equatable, Sendable {
    public static let zeroHash = String(repeating: "0", count: 64)

    public var version = 1
    public var vaultID: String
    public var deviceID: String
    public var epoch: UInt32
    public var firstSequence: UInt64
    public var lastSequence: UInt64
    public var recordCount: Int
    public var bodyDigest: String
    public var previousManifestHash: String
    public var createdAt: Date
    public var signerKeyID: String
    public var snapshot: Bool?
    public var signature: String = ""
    public var pqSignature: String?

    public func signingBytes() throws -> Data {
        var unsigned = self
        unsigned.signature = ""
        unsigned.pqSignature = nil
        return try Self.canonical(unsigned)
    }

    public func hash() throws -> String {
        try Data(SHA256.hash(data: Self.canonical(self))).hexString
    }

    func signed(by keys: SyncDeviceKeys) throws -> SyncManifest {
        var copy = self
        let sigs = try keys.signHybrid(signingBytes(), context: "manifest")
        copy.signature = sigs.classical.base64EncodedString()
        copy.pqSignature = sigs.pq?.base64EncodedString()
        return copy
    }

    func verify(trust: SyncTrust, enforcePostQuantum: Bool = PostQuantumSupport.isAvailable) throws {
        guard let signature = Data(base64Encoded: signature) else { throw SyncError.badSignature }
        let pqSig: Data?
        if let encodedPQ = pqSignature {
            guard let decoded = Data(base64Encoded: encodedPQ) else { throw SyncError.badSignature }
            pqSig = decoded
        } else {
            pqSig = nil
        }
        try trust.verify(
            signature,
            pqSignature: pqSig,
            over: signingBytes(),
            context: "manifest",
            signerID: signerKeyID,
            deviceID: deviceID,
            enforcePostQuantum: enforcePostQuantum
        )
    }

    static func canonical(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return try encoder.encode(value)
    }

    static func decode(_ data: Data) throws -> SyncManifest {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(SyncManifest.self, from: data)
    }
}
