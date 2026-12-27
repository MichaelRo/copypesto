// SPDX-License-Identifier: MIT
import Foundation

/// The Mac's way to the history's key at launch: look without asking, then ask once, when the person says so.
public struct HistoryKeychain: Sendable {
    private let sample: HistoryKeySample
    private let vault: HistoryKeyVault

    public init(sample: HistoryKeySample) {
        self.init(sample: sample, vault: .shared)
    }

    init(sample: HistoryKeySample, vault: HistoryKeyVault) {
        self.sample = sample
        self.vault = vault
    }

    public func access() -> HistoryKeyAccess {
        vault.access(sample: sample)
    }

    /// For an install that holds no history yet: a key another copy of Pesto left opens nothing here, so nobody is
    /// asked about it, and it is left where it is.
    public func passOverLeftoverKey() throws {
        guard [.needsApproval, .opensNothing].contains(vault.access(sample: sample)) else { return }
        try vault.startOver()
    }

    public func unlock() {
        KeychainQuestions.unlock()
    }

    public func ask() -> KeyApproval.Answer {
        vault.ask(sample: sample)
    }
}
