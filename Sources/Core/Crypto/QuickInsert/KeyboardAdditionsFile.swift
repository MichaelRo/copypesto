// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// The keyboard's additions in the app group (ADR 0022): written by the keyboard, removed by the app on Clear History,
/// the History Lock and when the keyboard is turned off. Sealed under a key derived from the quick-insert key, so that
/// key still opens only the set, and the additions key only this file.
public struct KeyboardAdditionsFile: Sendable {
    private let file: SealedGroupFile

    public init(root: URL) {
        file = SealedGroupFile(root: root, format: .keyboardAdditions)
    }

    public static var current: KeyboardAdditionsFile? {
        AppPaths.sharedGroupDirectory.map(KeyboardAdditionsFile.init(root:))
    }

    public var exists: Bool {
        file.exists
    }

    public static func key(from setKey: SymmetricKey) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: setKey, info: Data("pesto.keyboard-additions.v1".utf8), outputByteCount: 32
        )
    }

    public func write(_ additions: KeyboardAdditions, setKey: SymmetricKey) throws {
        guard !additions.items.isEmpty else { return remove() }
        try file.write(additions, with: Self.key(from: setKey))
    }

    /// No file reads as no additions; a file that will not open throws.
    public func read(setKey: SymmetricKey) throws -> KeyboardAdditions {
        do {
            return try file.read(KeyboardAdditions.self, with: Self.key(from: setKey))
        } catch QuickInsertError.missing {
            return KeyboardAdditions()
        }
    }

    public func remove() {
        file.remove()
    }
}
