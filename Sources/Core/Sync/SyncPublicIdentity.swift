// SPDX-License-Identifier: MIT
import Foundation

/// `devices/<id>/identity.pestokey`: the public halves of an enrolled Mac's keys, signed by the Mac, readable by anyone
/// with the folder. A Mac that wants to join reads one to learn which approver's words to show, before it has the
/// sync key. It carries nothing secret; what protects the join is the person comparing the words on both screens.
public struct SyncPublicIdentity: Codable, Equatable, Sendable {
    public var deviceID: String
    public var name: String
    public var keys: SyncDevicePublicKeys
    public var signature: String = ""
    public var pqSignature: String?

    public init(deviceID: String, name: String, keys: SyncDevicePublicKeys) {
        self.deviceID = deviceID
        self.name = name
        self.keys = keys
    }

    private func signingBytes() throws -> Data {
        var unsigned = self
        unsigned.signature = ""
        unsigned.pqSignature = nil
        return try SyncManifest.canonical(unsigned)
    }

    public func serialized(signedBy device: SyncDeviceKeys) throws -> Data {
        var copy = self
        let sigs = try device.signHybrid(signingBytes(), context: "public-identity")
        copy.signature = sigs.classical.base64EncodedString()
        copy.pqSignature = sigs.pq?.base64EncodedString()
        return try SyncManifest.canonical(copy)
    }

    public static func parse(_ data: Data, enforcePostQuantum: Bool = PostQuantumSupport.isAvailable) throws
        -> SyncPublicIdentity
    {
        let identity = try JSONDecoder().decode(SyncPublicIdentity.self, from: data)
        guard SyncDeviceID.isValid(identity.deviceID) else { throw SyncError.malformed("device id") }
        try identity.keys.validatePostQuantumKeys()
        guard let signature = Data(base64Encoded: identity.signature) else { throw SyncError.badSignature }
        let pqSig: Data?
        if let encodedPQ = identity.pqSignature {
            guard let decoded = Data(base64Encoded: encodedPQ) else { throw SyncError.badSignature }
            pqSig = decoded
        } else {
            pqSig = nil
        }
        try identity.keys.verifyHybrid(
            classical: signature,
            pq: pqSig,
            over: identity.signingBytes(),
            context: "public-identity",
            enforcePostQuantum: enforcePostQuantum
        )
        return identity
    }
}
