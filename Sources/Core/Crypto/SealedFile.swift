// SPDX-License-Identifier: MIT
import Foundation

/// A small file the app keeps only for speed, sealed like the store: AES-GCM under the install's key, bound to the
/// file's name so a copy under another name does not open. Anything that does not open, including the plaintext an
/// older version wrote, reads as nothing and is removed.
public struct SealedFile: Sendable {
    public let url: URL
    private let encryption: BlobEncryption

    private struct Sealed: Codable {
        let nonce: Data
        let ciphertext: Data
    }

    public init(url: URL, encryption: BlobEncryption = BlobEncryption()) {
        self.url = url
        self.encryption = encryption
    }

    private var associatedData: Data {
        Data("pesto.sealed-file:\(url.lastPathComponent)".utf8)
    }

    public func write(_ plaintext: Data) throws {
        let envelope = try encryption.encrypt(plaintext, associatedData: associatedData)
        let data = try JSONEncoder().encode(Sealed(nonce: envelope.nonce, ciphertext: envelope.ciphertext))
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try PrivateFile.write(data, to: url)
    }

    public enum ReadResult: Equatable, Sendable {
        case ok(Data)
        case missing
        /// The file exists but could not be read right now (I/O error, locked file protection, or Keychain
        /// unavailable). The file is kept intact so a later launch can read it.
        case unavailable
        /// The file bytes were read and the key was available, but decoding or decryption failed.
        case corrupt
    }

    public func readResult(removeIfCorrupt: Bool = true) -> ReadResult {
        guard FileManager.default.fileExists(atPath: url.path) else { return .missing }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return .unavailable
        }
        guard let sealed = try? JSONDecoder().decode(Sealed.self, from: data) else {
            if removeIfCorrupt { remove() }
            return .corrupt
        }
        do {
            let plaintext = try encryption.decrypt(
                BlobEncryption.EncryptedEnvelope(ciphertext: sealed.ciphertext, nonce: sealed.nonce),
                associatedData: associatedData
            )
            return .ok(plaintext)
        } catch BlobEncryption.Error.keychainAccessFailed, BlobEncryption.Error.keyMissing {
            return .unavailable
        } catch {
            if removeIfCorrupt { remove() }
            return .corrupt
        }
    }

    public func read() -> Data? {
        if case let .ok(plaintext) = readResult(removeIfCorrupt: true) { return plaintext }
        return nil
    }

    public func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}
