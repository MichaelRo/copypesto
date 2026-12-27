// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("What an import tells the person")
struct ImportReportTests {
    private func plan(history: Int, leftOut: Int = 0, tooOld: Int = 0, known: Int = 0) -> PasteImportPlan {
        let entries = (0..<history).map {
            PasteImportPlan.Entry(
                snippetKey: Int64($0), dataKey: Int64($0), bytes: 1, timestamp: .now, pinboard: nil
            )
        }
        var plan = PasteImportPlan(
            pinboards: [], history: entries, libraryClips: history + leftOut + tooOld + known,
            leftOut: .init(.unreadable, leftOut),
            pinboardsLeftByCap: 0, historyLeftByCap: 0, historyTooOld: tooOld, historyOverLimit: 0,
            displacedExisting: 0
        )
        plan.alreadyInPesto = known
        return plan
    }

    private func summary(
        imported: Int, skipped: Int = 0, alreadyHere: Int = 0, leftByLimits: Int = 0
    )
    -> PasteMigrator.Summary {
        var summary = PasteMigrator.Summary(imported: imported, skipped: skipped)
        summary.alreadyHere = alreadyHere
        summary.leftByLimits = leftByLimits
        return summary
    }

    @Test("every clip of the library is in exactly one of the counts")
    func whenFinished_thenTheCountsAddUp() {
        let plan = plan(history: 20, leftOut: 3, tooOld: 5, known: 4)
        let result = ImportReport(
            summary: summary(imported: 10, skipped: 7, alreadyHere: 6, leftByLimits: 3), plan: plan,
            includingHistory: true
        )

        #expect(result.imported == 10 && result.alreadyHere == 10 && result.leftOut == 4 && result.stayed == 8)
        #expect(result.imported + result.alreadyHere + result.leftOut + result.stayed == plan.libraryClips)
    }

    @Test("history the person left out counts as staying in the other app")
    func whenHistoryIsOff_thenItStayed() {
        let result = ImportReport(summary: summary(imported: 0), plan: plan(history: 20), includingHistory: false)

        #expect(result.stayed == 20 && result.leftOut == 0)
    }
}
