// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation

/// What an import of another app's library came to, for the line the person reads afterwards.
public struct ImportReport: Equatable, Sendable {
    public let imported: Int
    /// Clips Pesto already held.
    public let alreadyHere: Int
    /// Clips that could not come in: what the sheet said would stay out, an excluded app's, a copy marked concealed.
    public let leftOut: Int
    /// Clips that stayed behind because of the import's limits, the retention setting, or because the person left the
    /// history out.
    public let stayed: Int
    public let isUndoable: Bool

    public init(summary: PasteMigrator.Summary, plan: PasteImportPlan, includingHistory: Bool) {
        imported = summary.imported
        alreadyHere = summary.alreadyHere + plan.alreadyInPesto
        leftOut = summary.skipped - summary.alreadyHere + plan.unusable
        stayed = plan.leftByLimits + summary.leftByLimits + (includingHistory ? 0 : plan.history.count)
        isUndoable = summary.isUndoable
    }
}
#endif
