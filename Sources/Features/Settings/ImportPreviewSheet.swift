// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// What is about to come in from another app and what stays behind, shown before anything is imported.
struct ImportPreviewSheet: View {
    let preview: ImportPreview
    let onCancel: () -> Void
    let onImport: (Bool) -> Void
    @State private var includeHistory = true

    private var plan: PasteImportPlan {
        preview.plan
    }

    private var importsHistory: Bool {
        includeHistory || !preview.hasPins
    }

    private var importCount: Int {
        preview.importCount(includingHistory: importsHistory)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Import from \(preview.appName)")
                .font(.title3.weight(.semibold))
            if plan.isLimited {
                Text(limitedSummary)
                    .accessibilityIdentifier(AccessibilityID.importPreviewLimits)
            }
            found
            ImportPreviewNotes(preview: preview, importsHistory: importsHistory)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier(AccessibilityID.importPreviewCancel)
                Button("Import") { onImport(importsHistory) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(importCount == 0)
                    .accessibilityIdentifier(AccessibilityID.importPasteConfirm)
            }
        }
        .padding(20)
        .frame(width: 420)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.importPreviewSheet)
    }

    @ViewBuilder
    private var found: some View {
        if let summary = plan.pinSummary {
            Text(pinnedLine(summary))
        }
        if preview.historyCount > 0 {
            if preview.hasPins {
                Toggle(
                    "Also import clipboard history (\(CountText.clips(preview.historyCount)))",
                    isOn: $includeHistory
                )
                .pestoCheckboxToggleStyle()
                .accessibilityIdentifier(AccessibilityID.importPreviewHistoryToggle)
            } else {
                Text("Found \(CountText.clips(preview.historyCount)) of clipboard history.")
            }
        } else if !preview.hasPins, !plan.isLimited {
            Text("There is nothing new to import.")
        }
    }

    private func pinnedLine(_ summary: String) -> String {
        let found = String(
            localized: "Found \(CountText.clips(preview.pinnedCount)) pinned in \(preview.appName): \(summary)."
        )
        return found + " " + String(localized: "They go into collections, and the clips are pinned.")
    }

    private var limitedSummary: String {
        let library = CountText.clips(plan.libraryClips)
        let lead = switch plan.lead(includingHistory: importsHistory) {
        case .nothing: ""
        case let .pinboardsAndNewest(count): String(localized: "your collections and the newest \(count.formatted())")
        case .pinboards: String(localized: "your collections")
        case let .newest(count): String(localized: "the newest \(count.formatted())")
        case let .firstPinboards(count): String(localized: "the first \(count.formatted()) from your collections")
        }
        guard !lead.isEmpty else {
            return String(localized: "There is nothing new to import.")
        }
        return String(localized: "\(importCount.formatted()) of \(library) will be imported: \(lead).")
    }
}

/// The small print of the import sheet: every clip that stays behind, with the reason, and what Undo can do.
struct ImportPreviewNotes: View {
    let preview: ImportPreview
    let importsHistory: Bool

    private var plan: PasteImportPlan {
        preview.plan
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            limits
            if plan.alreadyInPesto > 0 {
                Text("\(plan.alreadyInPesto) are already in Pesto and will be skipped.")
            }
            leftOut
            if lockedClips > 0 {
                Text("\(lockedClips) clips are locked in Paste. New ones go into a locked collection.")
                Text("Clips Pesto already has stay where they are.")
            }
            if !preview.isUndoable(includingHistory: importsHistory) {
                Text("Undo cannot take back more than \(UndoPolicy.maxClipsPerEntry) clips at once.")
            }
            Text(footer)
                .fixedSize(horizontal: false, vertical: true)
        }
        .pestoCaption()
    }

    private var lockedClips: Int {
        plan.pinboards.count(where: \.pinboardIsLocked)
    }

    @ViewBuilder
    private var limits: some View {
        if importsHistory {
            if plan.historyTooOld > 0 {
                Text("\(plan.historyTooOld) clips are older than the Keep clips for limit and stay behind.")
                    .accessibilityIdentifier(AccessibilityID.importPreviewExpiring)
            }
            if plan.historyOverLimit > 0 {
                Text("\(plan.historyOverLimit) clips are past the Keep at most limit and stay behind.")
            }
            if plan.historyLeftByRetention > 0 {
                Text("To bring in more, raise the limit in Settings \u{2192} Data.")
            }
            if plan.displacedExisting > 0 {
                Text("\(plan.displacedExisting) of your older Pesto clips will go to make room.")
            }
        }
        if plan.historyLeftByCap + plan.pinboardsLeftByCap > 0 {
            Text("Pesto imports at most \(capClips) or \(capSize) at a time.")
        }
    }

    @ViewBuilder
    private var leftOut: some View {
        if plan.leftOut[.missingFile] > 0 {
            Text("\(plan.leftOut[.missingFile]) clips lost their picture, file or text in the app and are left out.")
        }
        if plan.leftOut[.tooLarge] > 0 {
            Text("\(plan.leftOut[.tooLarge]) clips are too large for Pesto and are left out.")
        }
        if plan.leftOut[.overBudget] > 0 {
            Text("\(plan.leftOut[.overBudget]) clips are past what one import can hold and are left out.")
        }
        if plan.leftOut[.concealed] > 0 {
            Text("\(plan.leftOut[.concealed]) clips were marked private, as passwords are, and are left out.")
        }
        if plan.leftOut[.sample] > 0 {
            Text("\(plan.leftOut[.sample]) sample clips that came with the app are left out.")
        }
        if plan.leftOut[.unreadable] > 0 {
            Text("\(plan.leftOut[.unreadable]) clips are empty or of a kind Pesto cannot read, and are left out.")
        }
    }

    private var capClips: String {
        CountText.clips(ImportCap.perImport.maxClips)
    }

    private var capSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(ImportCap.perImport.maxBytes), countStyle: .decimal)
    }

    private var footer: String {
        String(localized: """
        Pesto reads a copy of the \(preview.appName) library. \(preview.appName) is not changed, and clips you have \
        are skipped.
        """)
    }
}
