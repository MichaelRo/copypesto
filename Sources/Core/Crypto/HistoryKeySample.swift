// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// A few sealed rows of this history, to tell its own key from any other key in the Keychain.
public struct HistoryKeySample: Sendable {
    public struct Row: Sendable {
        let envelope: BlobEncryption.EncryptedEnvelope
        let associatedData: Data?

        public init(envelope: BlobEncryption.EncryptedEnvelope, associatedData: Data?) {
            self.envelope = envelope
            self.associatedData = associatedData
        }
    }

    public static let none = HistoryKeySample(rows: [])
    private let rows: [Row]

    public init(rows: [Row]) {
        self.rows = rows
    }

    /// nil when nothing is stored to try the key on. One damaged row does not make a key wrong.
    public func opens(_ key: SymmetricKey) -> Bool? {
        guard !rows.isEmpty else { return nil }
        return rows.contains { row in
            do {
                _ = try BlobEncryption.unseal(row.envelope, using: key, associatedData: row.associatedData)
                return true
            } catch {
                return false
            }
        }
    }
}
