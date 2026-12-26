// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

extension SyncStatus {
    private func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    var title: String {
        switch self {
        case .off: "Sync is off"
        case .paused: "Paused"
        case .upToDate: "Up to date"
        case .receiving: "Receiving from your other devices"
        case .waitingForFolder: "Waiting for the Folder"
        case .folderMissing: "Folder Missing"
        case let .nothingNew(since): "Nothing New Since \(time(since))"
        case .needsKey: "New key needed"
        case let .storageFull(isICloud):
            if isICloud { String(localized: "iCloud Drive is full") } else { String(localized: "Sync folder is full") }
        case .refused: "Refused"
        }
    }

    func detail(inICloudDrive: Bool) -> String {
        switch self {
        case .off: SyncCopy.offDetail
        case .paused: String(localized: "Your history is locked. Sync resumes when you unlock it.")
        case let .upToDate(date): String(localized: "Checked at \(time(date)).")
        case let .receiving(done, total): String(localized: "\(done) of \(total) files. The shelf stays usable.")
        case .waitingForFolder:
            if inICloudDrive {
                String(localized: "iCloud Drive has not finished downloading it.")
            } else {
                String(localized: "Pesto is waiting for the files of your other devices.")
            }
        case .folderMissing: String(localized: "The Pesto Sync folder was moved or deleted.")
        case .nothingNew:
            if inICloudDrive {
                String(localized: "Your other devices may be asleep, or iCloud Drive is paused.")
            } else {
                String(localized: "Your other devices may be asleep, or the folder is not up to date.")
            }
        case .needsKey: String(localized: "Sync was reset on another device. Enter its new recovery key.")
        case .storageFull: String(localized: "New clips wait on this Mac until space is free.")
        case let .refused(reason): reason
        }
    }

    var dotColor: Color {
        switch self {
        case .upToDate, .receiving: .statusGood
        case .refused, .folderMissing, .storageFull: .statusBad
        case .waitingForFolder, .nothingNew, .needsKey, .paused: .statusWarning
        case .off: .secondary
        }
    }

    var chipText: String {
        switch self {
        case .off: String(localized: "Sync: Off")
        case .upToDate: String(localized: "Sync: Up to date")
        case .receiving: String(localized: "Sync: Receiving")
        case .paused: String(localized: "Sync: Paused")
        case .refused: String(localized: "Sync: Refused")
        default: String(localized: "Sync: Needs You")
        }
    }
}
