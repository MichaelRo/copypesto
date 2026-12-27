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
        case .keyClosed: "Paused"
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
        case .waitingForFolder: Self.waitingDetail(inICloudDrive: inICloudDrive)
        case .folderMissing: String(localized: "The Pesto Sync folder was moved or deleted.")
        case .nothingNew: Self.nothingNewDetail(inICloudDrive: inICloudDrive)
        case .needsKey: String(localized: "Sync was reset on another device. Enter its new recovery key.")
        case .keyClosed: String(localized: "macOS needs your OK before Pesto can use the keys it syncs with.")
        case .storageFull: String(localized: "New clips wait on this Mac until space is free.")
        case let .refused(reason): reason
        }
    }

    private static func waitingDetail(inICloudDrive: Bool) -> String {
        inICloudDrive
            ? String(localized: "iCloud Drive has not finished downloading it.")
            : String(localized: "Pesto is waiting for the files of your other devices.")
    }

    private static func nothingNewDetail(inICloudDrive: Bool) -> String {
        inICloudDrive
            ? String(localized: "Your other devices may be asleep, or iCloud Drive is paused.")
            : String(localized: "Your other devices may be asleep, or the folder is not up to date.")
    }

    var dotColor: Color {
        switch self {
        case .upToDate, .receiving: .statusGood
        case .refused, .folderMissing, .storageFull: .statusBad
        case .waitingForFolder, .nothingNew, .needsKey, .keyClosed, .paused: .statusWarning
        case .off: .secondary
        }
    }

    var chipText: String {
        switch self {
        case .off: String(localized: "Sync: Off")
        case .upToDate: String(localized: "Sync: Up to date")
        case .receiving: String(localized: "Sync: Receiving")
        case .paused, .keyClosed: String(localized: "Sync: Paused")
        case .refused: String(localized: "Sync: Refused")
        default: String(localized: "Sync: Needs You")
        }
    }
}
