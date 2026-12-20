// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

extension StorageService {
    /// Marks for sending again, with the stamps they already have, everything whose latest change this Mac wrote: its
    /// clips, collections and the deletions it made in the last year. A snapshot of this Mac's log is made of these, so
    /// the older segments can go. What other Macs wrote stays in their logs.
    @discardableResult
    func markOwnForSnapshot(deviceID: String, tombstoneAge: TimeInterval = 365 * 86_400, now: Date = .now) async throws
    -> Int {
        var count = 0
        func mine(_ encoded: String?) -> Bool {
            encoded.flatMap(SyncStamp.init(encoded:))?.deviceID == deviceID
        }
        try await forEachClip { item in
            guard mine(item.changeClock) || mine(item.syncWithdrawnClock) else { return }
            item.syncDirty = true
            count += 1
        }
        for board in try modelContext.fetch(FetchDescriptor<Pinboard>()) where mine(board.changeClock) {
            board.syncDirty = true
            count += 1
        }
        let oldest = now.addingTimeInterval(-tombstoneAge)
        for row in try modelContext.fetch(FetchDescriptor<DeletedItemTombstone>()) where mine(row.changeClock) {
            guard row.deletedAt > oldest else { continue }
            row.syncDirty = true
            count += 1
        }
        try saveOrRollback()
        return count
    }

    /// Takes over the clips, collections and deletions whose latest change was written by Macs that have left (they
    /// said so, and their folders are gone, and with them their logs): they get this Mac's device id with their
    /// original wall time and counter, so newer changes from other devices still win.
    @discardableResult
    func adoptClips(fromDevices departed: Set<String>, now: Date = .now) async throws -> Int {
        guard !departed.isEmpty, let clock = SyncJournal.clock(for: modelContainer) else { return 0 }
        func leaver(_ encoded: String?) -> Bool {
            encoded.flatMap(SyncStamp.init(encoded:)).map { departed.contains($0.deviceID) } ?? false
        }
        func reassigned(_ encoded: String?) -> String {
            if let old = encoded.flatMap(SyncStamp.init(encoded:)) {
                return SyncStamp(wallMillis: old.wallMillis, counter: old.counter, deviceID: clock.deviceID).encoded
            }
            return clock.next().encoded
        }
        var count = 0
        try await forEachClip { item in
            guard leaver(item.changeClock) else { return }
            item.syncFingerprint = item.syncFingerprintValue()
            item.changeClock = reassigned(item.changeClock)
            item.syncDirty = true
            count += 1
        }
        for board in try modelContext.fetch(FetchDescriptor<Pinboard>()) where leaver(board.changeClock) {
            board.syncFingerprint = board.syncFingerprintValue()
            board.changeClock = reassigned(board.changeClock)
            board.syncDirty = true
            count += 1
        }
        let oldest = now.addingTimeInterval(-Self.tombstoneLifetime)
        for row in try modelContext.fetch(FetchDescriptor<DeletedItemTombstone>()) where leaver(row.changeClock) {
            guard row.deletedAt > oldest else { continue }
            row.changeClock = reassigned(row.changeClock)
            row.syncDirty = true
            count += 1
        }
        try saveOrRollback()
        return count
    }
}
