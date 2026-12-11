// SPDX-License-Identifier: MIT
import Foundation

/// One row of Devices in This Sync (ADR 0122): only what this device verified, never what the folder merely holds.
public struct SyncDeviceEntry: Equatable, Sendable, Identifiable {
    public struct Admission: Equatable, Sendable {
        public var approverName: String
        public var approverIsThisDevice: Bool
        public var byCode: Bool

        public init(approverName: String, approverIsThisDevice: Bool, byCode: Bool) {
            self.approverName = approverName
            self.approverIsThisDevice = approverIsThisDevice
            self.byCode = byCode
        }
    }

    public let id: String
    public var name: String
    public var kind: SyncDeviceKind?
    public var isThisDevice: Bool
    public var firstSeen: Date
    /// When the newest change received from it was written, never later than now; nil for this device and for one that
    /// has sent nothing yet.
    public var lastChange: Date?
    /// Something was received from it. A mark made before changes were dated has no `lastChange`.
    public var hasReceived: Bool
    /// Its files are gone from the folder although it never used Leave Sync.
    public var isVanished: Bool
    /// Its details file opened under its verified keys on the last pass.
    public var hasDetails: Bool
    public var addedBy: Admission?
    /// Another row has the same name, so this one also says when it was first seen.
    public var sharesName: Bool

    public init(
        id: String, name: String, kind: SyncDeviceKind?, isThisDevice: Bool, firstSeen: Date, lastChange: Date? = nil,
        hasReceived: Bool = false, isVanished: Bool = false, hasDetails: Bool = true, addedBy: Admission? = nil,
        sharesName: Bool = false
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.isThisDevice = isThisDevice
        self.firstSeen = firstSeen
        self.lastChange = lastChange
        self.hasReceived = hasReceived || lastChange != nil
        self.isVanished = isVanished
        self.hasDetails = hasDetails
        self.addedBy = addedBy
        self.sharesName = sharesName
    }

    public static func markingSharedNames(_ entries: [SyncDeviceEntry]) -> [SyncDeviceEntry] {
        let key = { (entry: SyncDeviceEntry) in entry.name.folding(options: [.caseInsensitive], locale: nil) }
        let counts = Dictionary(grouping: entries, by: key).mapValues(\.count)
        return entries.map { entry in
            var marked = entry
            marked.sharesName = (counts[key(entry)] ?? 0) > 1
            return marked
        }
    }
}
