// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// Which clips may leave this Mac (ADR 0017). A clip that holds a secret stays unless the person opted in to syncing
/// those; a credential (a password manager's copy kept under an allowance, ADR 0004) never goes; a clip over 10 MB
/// does not go; a clip that has not been judged yet waits, because its category is not known (ADR 0006).
public enum SyncEligibility {
    public enum Verdict: Equatable, Sendable {
        case send
        case waitForJudgment
        case staysHere(Reason)
    }

    public enum Reason: Equatable, Sendable {
        case sensitive
        case credential
        case tooLarge
    }

    public static func verdict(for item: ClipboardItem, includeSensitive: Bool) -> Verdict {
        if item.analysisPending { return .waitForJudgment }
        if item.isKeptConcealedCopy { return .staysHere(.credential) }
        if item.byteSize > AutoBackupSettings.largestClipBytes { return .staysHere(.tooLarge) }
        if item.sensitivityRaw != nil, !includeSensitive { return .staysHere(.sensitive) }
        return .send
    }

    /// A clip that was written to the log and now must not be there (it was marked sensitive after it synced, or the
    /// person turned the sensitive option off): the log gets a withdrawal, which the other Macs treat as a deletion.
    /// Only the device that originated the clip may withdraw it; received clips stay local when hidden on a receiver.
    public static func needsWithdrawal(_ item: ClipboardItem, includeSensitive: Bool) -> Bool {
        guard item.syncEmittedClock != nil else { return false }
        if item.syncArrived == true || (item.syncArrived == nil && item.syncOrigin != nil) {
            return false
        }
        if case .staysHere = verdict(for: item, includeSensitive: includeSensitive) { return true }
        return false
    }

    /// Counts clips currently held back from sync, using the same rules as `verdict(for:includeSensitive:)`.
    public static func staysHereCount(in context: ModelContext, includeSensitive: Bool) -> Int {
        let big = AutoBackupSettings.largestClipBytes
        if !includeSensitive {
            let descriptor = FetchDescriptor<ClipboardItem>(
                predicate: #Predicate { $0.sensitivityRaw != nil || $0.byteSize > big }
            )
            return (try? context.fetchCount(descriptor)) ?? 0
        }
        let alwaysHeld = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.sensitivityRaw == "credential" || $0.byteSize > big }
        )
        let baseCount = (try? context.fetchCount(alwaysHeld)) ?? 0
        // Concealed copies kept under an allowance can carry a non-credential category (e.g. apiKey);
        // `isKeptConcealedCopy` lives inside sealed metadata, so check only the remaining sensitive rows.
        let otherSensitive = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate {
                $0.sensitivityRaw != nil && $0.sensitivityRaw != "credential" && $0.byteSize <= big
            }
        )
        let concealedOther = ((try? context.fetch(otherSensitive)) ?? []).count { item in
            if case .staysHere = verdict(for: item, includeSensitive: true) { return true }
            return false
        }
        return baseCount + concealedOther
    }
}
