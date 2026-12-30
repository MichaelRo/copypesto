// SPDX-License-Identifier: MIT
import Foundation

/// The rows of Review Your Setup for one platform, computed once when the sheet opens so nothing moves while the
/// person looks. Personal rows recommend only from the person's own numbers (`UsageEvidence`); a fixed
/// "Recommended: On" is kept for the two rows that do not depend on who you are.
public struct SetupReview: Equatable, Sendable {
    public struct Group: Equatable, Sendable {
        public let section: SetupSection
        public let rows: [SetupRow]
    }

    public static let worthALookLimit = 3

    public let worthALook: [SetupRow]
    public let sections: [Group]

    public init(
        platform: SetupPlatform,
        facts: SetupFacts,
        evidence: UsageEvidence,
        now: Date = .now,
        calendar: Calendar = .current
    ) {
        let layout = Self.layout(for: platform, facts: facts)
        let reader = EvidenceReader(evidence: evidence, now: now, calendar: calendar)
        let notes = Dictionary(
            uniqueKeysWithValues: layout.flatMap(\.choices)
                .map { ($0, Self.note(for: $0, facts: facts, reader: reader)) }
        )
        let candidates = layout.flatMap(\.choices).compactMap { choice -> SetupRow? in
            guard let note = notes[choice] else { return nil }
            switch note {
            case .attention: return SetupRow(choice: choice, note: note)
            case .evidence where !evidence.hasSeen(choice.rawValue): return SetupRow(choice: choice, note: note)
            default: return nil
            }
        }
        let top = Array(candidates.sorted(by: Self.isMoreUrgent).prefix(Self.worthALookLimit))
        let topChoices = Set(top.map(\.choice))
        worthALook = top
        sections = layout.compactMap { group in
            let rows = group.choices.filter { !topChoices.contains($0) && Self.isListed($0, note: notes[$0]) }
                .map { SetupRow(choice: $0, note: notes[$0] ?? SetupNote.none) }
            return rows.isEmpty ? nil : Group(section: group.section, rows: rows)
        }
    }

    /// The rows that sat in Worth a look and were left as they were: they keep their evidence line below but never
    /// come back to the top. Attention is never marked, because it stays until it is fixed.
    public func choicesToMarkSeen(resolved: Set<SetupChoice>) -> [SetupChoice] {
        worthALook.filter { row in
            if case .evidence = row.note { return !resolved.contains(row.choice) }
            return false
        }
        .map(\.choice)
    }

    /// The rows Mac setup's and iOS welcome's More Options sheets show, without notes (ADR 0012).
    public static func setupChoices(for platform: SetupPlatform) -> [SetupChoice] {
        switch platform {
        case .mac: [.remoteCopies, .linkPreviews, .retention, .updateChecks]
        case .iPhone, .iPad: [.remoteCopies, .retention]
        }
    }

    private struct Layout {
        let section: SetupSection
        let choices: [SetupChoice]
    }

    private static func layout(for platform: SetupPlatform, facts: SetupFacts) -> [Layout] {
        switch platform {
        case .mac:
            [
                Layout(section: .start, choices: [
                    .openShelf, .launchAtLogin, .accessibility, .pasteAccess, .updateChecks
                ]),
                Layout(section: .privacy, choices: [.historyLock, .linkPreviews, .remoteCopies, .screenSharing]),
                Layout(section: .history, choices: [.retention, .backup, .sync])
            ]
        case .iPhone, .iPad:
            [
                Layout(
                    section: .capture,
                    choices: [.addCopiesOnOpen, .keyboardAndAutoFill]
                        + (facts.keyboardIsSetUp ? [.keyboardSavesAutomatically] : [])
                ),
                Layout(section: .privacy, choices: [.historyLock, .linkPreviews]),
                Layout(section: .otherDevices, choices: [.sync, .remoteCopies]),
                Layout(section: .history, choices: [.retention, .backup])
            ]
        }
    }

    private static func isListed(_ choice: SetupChoice, note: SetupNote?) -> Bool {
        switch choice {
        case .accessibility, .pasteAccess:
            if case .attention = note { return true }
            return false
        default:
            return true
        }
    }

    private static func isMoreUrgent(_ lhs: SetupRow, _ rhs: SetupRow) -> Bool {
        switch (lhs.note, rhs.note) {
        case (.attention, .evidence): true
        case (.evidence, .attention): false
        case let (.evidence(left), .evidence(right)): left.count > right.count
        default: false
        }
    }

    private struct EvidenceReader {
        let evidence: UsageEvidence
        let now: Date
        let calendar: Calendar

        func count(_ kind: UsageEvidence.Kind) -> Int {
            evidence.count(of: kind, now: now, calendar: calendar)
        }

        func meets(_ kind: UsageEvidence.Kind, count: Int, days: Int) -> Bool {
            evidence.meets(kind, count: count, days: days, now: now, calendar: calendar)
        }
    }

    private static func note(for choice: SetupChoice, facts: SetupFacts, reader: EvidenceReader) -> SetupNote {
        if let attention = attention(for: choice, facts: facts) { return .attention(attention) }
        switch choice {
        case .launchAtLogin: return facts.launchesAtLogin ? .none : .recommendedOn
        case .updateChecks: return facts.checksForUpdates ? .none : .recommendedOn
        default: break
        }
        guard !facts.contentIsHidden, let evidence = evidence(for: choice, facts: facts, reader: reader) else {
            return .none
        }
        return .evidence(evidence)
    }

    private static func attention(for choice: SetupChoice, facts: SetupFacts) -> SetupAttention? {
        switch choice {
        case .accessibility where !facts.accessibilityTrusted: .accessibilityMissing
        case .pasteAccess where facts.pasteAccessNeedsAttention: .pasteAccessNeedsAttention
        case .backup where facts.backupProblem: .backupProblem
        case .addCopiesOnOpen where facts.addsCopiesOnOpen && facts.addCopiesBlocked: .addCopiesBlocked
        default: nil
        }
    }

    private static func evidence(for choice: SetupChoice, facts: SetupFacts, reader: EvidenceReader) -> SetupEvidence? {
        switch choice {
        case .linkPreviews:
            guard !facts.linkPreviews, facts.linksCopied.total >= 5, facts.linksCopied.days >= 3 else { return nil }
            return .linksCopied(facts.linksCopied.total)
        case .backup:
            guard !facts.backupIsSetUp, facts.pinnedAndSnippets >= 10 else { return nil }
            return .unprotectedClips(facts.pinnedAndSnippets)
        default:
            return usageEvidence(for: choice, facts: facts, reader: reader)
        }
    }

    private static func usageEvidence(
        for choice: SetupChoice,
        facts: SetupFacts,
        reader: EvidenceReader
    )
    -> SetupEvidence? {
        switch choice {
        case .openShelf:
            guard reader.meets(.shelfOpenedFromMenuBar, count: 5, days: 3),
                  reader.count(.shelfOpenedByShortcut) == 0 else { return nil }
            return .shelfFromMenuBar(reader.count(.shelfOpenedFromMenuBar))
        case .remoteCopies:
            guard !facts.keepsRemoteCopies, reader.meets(.remoteCopySkipped, count: 3, days: 2) else { return nil }
            return .remoteCopiesSkipped(reader.count(.remoteCopySkipped))
        case .addCopiesOnOpen:
            guard !facts.addsCopiesOnOpen, reader.meets(.copyAddedByHand, count: 5, days: 3) else { return nil }
            return .addedByHand(reader.count(.copyAddedByHand))
        case .keyboardAndAutoFill:
            guard !facts.keyboardIsSetUp, reader.meets(.copiedThenLeft, count: 6, days: 3) else { return nil }
            return .copiedThenLeft(reader.count(.copiedThenLeft))
        default:
            return nil
        }
    }
}
