// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import Security

/// Which of the stored keys is this history's. A name proves nothing: another copy of Pesto, or another app, can store
/// a key under any of them. Only a key that opens the history is used, and only when none of them does, and none is
/// still closed, is the history without its key.
enum HistoryKeySearch {
    struct Candidate: Hashable {
        let service: String
        let account: String
    }

    enum Read {
        case key(SymmetricKey)
        /// macOS wants the person's yes for it.
        case closed
        /// Not a key of Pesto's, or one that was tried before and does not open the history.
        case unusable
        case missing
        case failed(OSStatus)

        init(status: OSStatus, data: Data?) {
            switch status {
            case errSecSuccess:
                guard let data, data.count == SymmetricKeySize.bits256.bitCount / 8 else {
                    self = .unusable
                    return
                }
                self = .key(SymmetricKey(data: data))
            case errSecItemNotFound: self = .missing
            case _ where KeychainQuestions.needsPerson(status): self = .closed
            default: self = .failed(status)
            }
        }
    }

    enum Outcome: Equatable {
        case found(Candidate, SymmetricKey)
        case closed([Candidate])
        case failed(OSStatus)
        case noneOpens
        case nothingStored
    }

    static func run(
        _ candidates: [Candidate], read: (Candidate) -> Read, opens: (SymmetricKey) -> Bool?
    )
    -> Outcome {
        var closed: [Candidate] = []
        var failure: OSStatus?
        var sawAnother = false
        for candidate in candidates {
            switch read(candidate) {
            case let .key(key) where opens(key) != false: return .found(candidate, key)
            case .key, .unusable: sawAnother = true
            case .closed: closed.append(candidate)
            case let .failed(status): failure = failure ?? status
            case .missing: break
            }
        }
        if !closed.isEmpty { return .closed(closed) }
        if let failure { return .failed(failure) }
        return sawAnother ? .noneOpens : .nothingStored
    }
}
