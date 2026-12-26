// SPDX-License-Identifier: MIT
import Foundation

/// The names a history key can have. It is the first name on nearly every Mac. A key left by a copy of Pesto with
/// another signature cannot be replaced or removed by this one (macOS answers `errSecInvalidOwnerEdit`): it stays, and
/// this copy's key gets the next name. Which stored key is in use is decided by `HistoryKeySearch`, not by the name.
enum HistoryKeyAccount {
    static let limit = 99

    /// The history keys among Pesto's items, newest first.
    static func all(in accounts: [String]) -> [String] {
        accounts.compactMap(number).sorted(by: >).map(name)
    }

    /// A free name above all others, or a lower one once the numbers run out.
    static func next(after accounts: [String]) -> String? {
        let taken = accounts.compactMap(number)
        let highest = taken.max() ?? 0
        if highest < limit { return name(highest + 1) }
        return (1...limit).last { !taken.contains($0) }.map(name)
    }

    /// Whether one of these would be looked at before `account`.
    static func outranks(_ others: [String], _ account: String) -> Bool {
        guard let own = number(of: account) else { return false }
        return others.compactMap(number).contains { $0 > own }
    }

    private static func name(_ number: Int) -> String {
        number == 1 ? AppIdentity.blobKeyAccount : "\(AppIdentity.blobKeyAccount).\(number)"
    }

    private static func number(of account: String) -> Int? {
        if account == AppIdentity.blobKeyAccount { return 1 }
        guard let suffix = account.split(separator: ".").last, let number = Int(suffix),
              (2...limit).contains(number), name(number) == account else { return nil }
        return number
    }
}
