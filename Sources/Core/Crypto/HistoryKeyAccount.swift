// SPDX-License-Identifier: MIT
import Foundation
import Synchronization

/// The name of the Keychain item that holds the history's key. It is the first name on nearly every Mac. A key left by
/// a copy of Pesto with another signature, on a Mac with no history for it to open, cannot be read without the
/// person's password and cannot be removed by this one (macOS answers `errSecInvalidOwnerEdit`): it stays, and this
/// install's key gets the next name. So does a key the person allowed only once, stored again as this copy's own. The
/// highest number stored is the one in use.
public enum HistoryKeyAccount {
    private static let resolved = Mutex<String?>(nil)

    public static var current: String {
        #if os(macOS)
        guard RuntimeConfiguration.current.mode == .normal else { return AppIdentity.blobKeyAccount }
        return resolved.withLock { name in
            if let name { return name }
            guard KeychainQuestions.mayTouch else { return AppIdentity.blobKeyAccount }
            let found = newest(in: HistoryKeychain.storedAccounts())
            name = found
            return found
        }
        #else
        return AppIdentity.blobKeyAccount
        #endif
    }

    /// Only for an install that holds no history: from here on the old key is not looked at again.
    static func startNew() {
        use(next(after: HistoryKeychain.storedAccounts()))
    }

    static func use(_ account: String) {
        resolved.withLock { $0 = account }
    }

    static func earlier(than account: String, in stored: [String]) -> [String] {
        guard let limit = number(of: account) else { return [] }
        return stored.filter { number(of: $0).map { $0 < limit } ?? false }
    }

    static func newest(in stored: [String]) -> String {
        name(max(1, stored.compactMap(number).max() ?? 1))
    }

    static func next(after stored: [String]) -> String {
        name((stored.compactMap(number).max() ?? 1) + 1)
    }

    private static func name(_ number: Int) -> String {
        number == 1 ? AppIdentity.blobKeyAccount : "\(AppIdentity.blobKeyAccount).\(number)"
    }

    private static func number(of account: String) -> Int? {
        if account == AppIdentity.blobKeyAccount { return 1 }
        let prefix = "\(AppIdentity.blobKeyAccount)."
        guard account.hasPrefix(prefix), let number = Int(account.dropFirst(prefix.count)), number > 1 else {
            return nil
        }
        return number
    }
}
