// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The first thing in the Backup group: where the clips are, and what the backup is doing, in one line.
struct BackupSummaryRow: View {
    let chip: BackupChip
    let now: Date
    var sync: SyncStatus?
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    private var summary: String {
        chip.summaryText(now: now, calendar: calendar, locale: locale)
    }

    private var isSyncing: Bool {
        sync.map { $0 != .off } ?? false
    }

    private var place: String {
        isSyncing
            ? String(localized: "Your clips stay on your devices.") : String(localized: "Your clips stay on this Mac.")
    }

    private var headline: some View {
        Text(verbatim: place).font(.headline)
    }

    private var chips: some View {
        HStack(spacing: 8) {
            chipView(color: chip.dotColor, text: summary)
            if let sync { chipView(color: sync.dotColor, text: sync.chipText) }
        }
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                headline
                Spacer(minLength: 12)
                chips
            }
            VStack(alignment: .leading, spacing: 8) {
                headline
                chips
            }
            VStack(alignment: .leading, spacing: 8) {
                headline
                chipView(color: chip.dotColor, text: summary)
                if let sync { chipView(color: sync.dotColor, text: sync.chipText) }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(place) \(summary).\(sync.map { " \($0.chipText)." } ?? "")"
        )
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier(AccessibilityID.backupStatus)
    }

    private func chipView(color: Color, text: String) -> some View {
        HStack(spacing: 7) {
            Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(text).font(.callout).lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.primary.opacity(0.08)))
    }
}

/// What the backup last did, under its switch: a dot and one sentence, then when the next run is due.
struct BackupStatusLine: View {
    let chip: BackupChip
    let lastBytes: Int
    let lastMessage: String?
    let pulse: Int
    let automatic: Bool
    let deleteFailed: Bool
    let nextText: String?
    @State private var pulsing = false

    private var detail: String {
        switch chip {
        case .off: ""
        case .waiting: BackupMessages.waiting(automatic: automatic)
        case let .upToDate(date):
            String(
                localized: "Up to date. \(BackupMessages.size(lastBytes)), saved \(BackupStatus.lastBackupText(date))."
            )
        case .paused: BackupMessages.paused(deleteFailed: deleteFailed)
        case let .needsYou(problem): lastMessage ?? problem.explanation
        }
    }

    private var schedule: String? {
        guard case .upToDate = chip else { return nil }
        if !automatic { return String(localized: "Only when you choose Back Up Now.") }
        return nextText
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle()
                    .fill(chip.dotColor)
                    .frame(width: 8, height: 8)
                    .scaleEffect(pulsing ? 1.5 : 1)
                    .accessibilityHidden(true)
                Text(detail).font(.callout)
            }
            if let schedule { Text(schedule).pestoCaption().padding(.leading, 16) }
        }
        .padding(.top, 2)
        .onChange(of: pulse) { _, _ in
            withAnimation(Motion.animation(.pestoPop)) { pulsing = true }
            Task {
                try? await Task.sleep(for: .milliseconds(260))
                withAnimation(Motion.animation(.pestoWash)) { pulsing = false }
            }
        }
    }
}

extension BackupChip {
    var dotColor: Color {
        switch self {
        case .upToDate: .statusGood
        case .needsYou(.keyClosed): .statusWarning
        case .needsYou: .statusBad
        case .waiting, .paused, .off: .secondary
        }
    }
}

extension BackupProblem {
    var explanation: String {
        switch self {
        case .folderMissing: String(localized: "The folder is not available. Is the drive or iCloud Drive connected?")
        case .failed: String(localized: "The last backup could not be written.")
        case .refused: String(localized: "The last backup was left as it is. Choose Back Up Now to see why.")
        case .keyClosed: String(localized: "Paused. macOS needs your OK before Pesto can use the backup key.")
        }
    }
}
