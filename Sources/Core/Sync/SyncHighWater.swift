// SPDX-License-Identifier: MIT
import Foundation

/// How far this Mac has applied every other Mac's log: the highest sequence and the hash of that segment's manifest.
/// It is what makes a rolled-back, forked or re-ordered folder visible, and it is kept sealed in this Mac's own store.
public struct SyncHighWater: Codable, Equatable, Sendable {
    public struct SequenceHole: Codable, Equatable, Sendable {
        public var first: UInt64
        public var last: UInt64

        public init(first: UInt64, last: UInt64) {
            self.first = first
            self.last = last
        }

        public func contains(first segFirst: UInt64, last segLast: UInt64) -> Bool {
            segFirst >= first && segLast <= last
        }

        public func overlaps(first segFirst: UInt64, last segLast: UInt64) -> Bool {
            segFirst <= last && segLast >= first
        }
    }

    public struct Mark: Codable, Equatable, Sendable {
        public var epoch: UInt32
        public var sequence: UInt64
        public var manifestHash: String
        /// When the newest applied segment was written, by the writer's own clock (ADR 0017).
        public var lastChange: Date?
        /// Skipped sequence ranges from out-of-order snapshot arrival; filled when earlier segments arrive.
        public var holes: [SequenceHole]?
    }

    /// This device's own highest written sequence and manifest hash for an epoch, so an incomplete folder listing on
    /// relaunch never restarts numbering at 1.
    public struct OwnLogEnd: Codable, Equatable, Sendable {
        public var epoch: UInt32
        public var sequence: UInt64
        public var manifestHash: String

        public init(epoch: UInt32, sequence: UInt64, manifestHash: String) {
            self.epoch = epoch
            self.sequence = sequence
            self.manifestHash = manifestHash
        }
    }

    /// A device this one verified in the current epoch (ADR 0017), kept so a device whose files vanish stays listed.
    public struct Pin: Codable, Equatable, Sendable {
        public var name: String
        public var kind: String?
        public var firstSeen: Date
        public var addedBy: String?
        public var addedByCode: Bool?
        /// The keys of its verified record, to check that a departure marker is its own.
        public var keys: SyncDevicePublicKeys?
    }

    public enum Decision: Equatable, Sendable {
        case apply
        case duplicate
        /// An earlier segment is not here yet (still downloading); wait for it.
        case gap
    }

    /// The group this Mac joined and the newest epoch of it that it has opened. A folder that shows an older epoch (a
    /// newer vault file hidden) or a different group (one planted beside it) is refused, so neither can take the
    /// Mac back to a key someone else may hold. Cleared by Leave Sync and when the folder is changed.
    public struct VaultFloor: Codable, Equatable, Sendable {
        public var vaultID: String
        public var epoch: UInt32
    }

    public private(set) var marks: [String: Mark] = [:]
    public private(set) var vaultFloor: VaultFloor?
    /// Whether this device has stamped the history it held from before sync was on (`RestampScope.unstamped`). Nil on
    /// a record written before the repair existed, which is exactly the device that needs it; set once, so a clip
    /// copied during Pause Sync never leaves later.
    var sentUnstampedHistory: Bool?
    /// True from the moment this device admits a new epoch or begins its first announcement until `restampForSync`
    /// returns. Survives cancellation or crash so the next launch finishes sending the history under the new key.
    public var pendingRestamp: Bool?
    public private(set) var pins: [String: Pin]?
    /// The devices this one allowed in the current epoch, for its own details file.
    public private(set) var admitted: [SyncDeviceAbout.Admission]?
    /// Devices whose signed departure was seen in this epoch. A device that rejoins takes a new id, so one listed
    /// here is never listed again, even if its old files are put back.
    public private(set) var departed: Set<String>?
    /// This device's own highest written log segment in the current epoch.
    public private(set) var ownLogEnd: OwnLogEnd?

    private static let maxHoles = 64

    public init() {}

    /// Throws when the folder shows another group or an older epoch than the one this Mac has opened.
    public func check(vaultID: Data, epoch: UInt32) throws {
        guard let floor = vaultFloor else { return }
        guard floor.vaultID == vaultID.hexString else { throw SyncError.otherGroup }
        guard epoch >= floor.epoch else { throw SyncError.vaultWentBack }
    }

    /// Checks, then remembers the group and epoch this Mac has now opened.
    public mutating func admit(vaultID: Data, epoch: UInt32) throws {
        try check(vaultID: vaultID, epoch: epoch)
        // Reset Sync starts the list again. The floor is persisted, so this holds across launches and rejoins.
        if let floor = vaultFloor, epoch > floor.epoch {
            forgetDeviceList()
            pendingRestamp = true
        }
        vaultFloor = VaultFloor(vaultID: vaultID.hexString, epoch: epoch)
    }

    public mutating func resetMarks() {
        marks = [:]
        ownLogEnd = nil
        forgetDeviceList()
    }

    public mutating func recordOwnLogEnd(epoch: UInt32, sequence: UInt64, manifestHash: String) {
        if let existing = ownLogEnd, existing.epoch == epoch, existing.sequence > sequence { return }
        ownLogEnd = OwnLogEnd(epoch: epoch, sequence: sequence, manifestHash: manifestHash)
    }

    public func mark(for deviceID: String) -> Mark? {
        marks[deviceID]
    }

    /// Decides what to do with a segment's manifest (already authenticated and signed). Throws for anything that would
    /// take the log backwards or sideways.
    public func decide(_ manifest: SyncManifest, currentEpoch: UInt32) throws -> Decision {
        guard manifest.epoch == currentEpoch else { throw SyncError.wrongEpoch }
        // First contact with a device (or with its log in this epoch): a non-snapshot segment whose chain points at an
        // earlier segment waits for that predecessor instead of skipping it forever.
        guard let mark = marks[manifest.deviceID], mark.epoch == manifest.epoch else {
            if manifest.firstSequence > 1, manifest.snapshot != true,
               manifest.previousManifestHash != SyncManifest.zeroHash
            {
                return .gap
            }
            return .apply
        }
        if let holes = mark.holes,
           holes.contains(where: { $0.contains(first: manifest.firstSequence, last: manifest.lastSequence) })
        {
            return .apply
        }
        if manifest.lastSequence <= mark.sequence {
            if manifest.lastSequence == mark.sequence, try manifest.hash() != mark.manifestHash { throw SyncError.fork }
            return .duplicate
        }
        if manifest.firstSequence <= mark.sequence { throw SyncError.fork }
        if mark.manifestHash == SyncManifest.zeroHash, manifest.previousManifestHash == SyncManifest.zeroHash {
            return .apply
        }
        if manifest.firstSequence > mark.sequence + 1 { return manifest.snapshot == true ? .apply : .gap }
        guard manifest.previousManifestHash == mark.manifestHash else { throw SyncError.brokenChain }
        return .apply
    }

    /// Remembers an older-epoch segment skipped before this peer wrote any segment in `epoch`, so future passes do not
    /// re-read older-epoch files. Never overwrites a real applied mark in `epoch`.
    public mutating func recordSkippedEpoch(deviceID: String, epoch: UInt32, throughSequence: UInt64) {
        if let existing = marks[deviceID], existing.epoch == epoch {
            guard existing.manifestHash == SyncManifest.zeroHash, throughSequence > existing.sequence else { return }
        }
        marks[deviceID] = Mark(
            epoch: epoch, sequence: throughSequence, manifestHash: SyncManifest.zeroHash,
            lastChange: nil, holes: nil
        )
    }

    public mutating func record(_ manifest: SyncManifest) throws {
        let existing = marks[manifest.deviceID].flatMap { $0.epoch == manifest.epoch ? $0 : nil }
        if var mark = existing, manifest.lastSequence <= mark.sequence {
            let updated = Self.subtract(
                first: manifest.firstSequence, last: manifest.lastSequence, from: mark.holes ?? []
            )
            mark.holes = updated.isEmpty ? nil : updated
            marks[manifest.deviceID] = mark
            return
        }
        var holes = existing?.holes ?? []
        let expectedFirst = (existing?.sequence ?? 0) + 1
        // A segment with `previousManifestHash == zeroHash` starts this peer's log for `manifest.epoch` (e.g. after
        // Reset Sync); earlier sequence numbers belong to older epochs and must never become holes.
        if manifest.firstSequence > expectedFirst, manifest.previousManifestHash != SyncManifest.zeroHash {
            holes.append(SequenceHole(first: expectedFirst, last: manifest.firstSequence - 1))
            if holes.count > Self.maxHoles { holes = Array(holes.suffix(Self.maxHoles)) }
        }
        marks[manifest.deviceID] = try Mark(
            epoch: manifest.epoch, sequence: manifest.lastSequence, manifestHash: manifest.hash(),
            lastChange: manifest.createdAt, holes: holes.isEmpty ? nil : holes
        )
    }

    private static func subtract(first: UInt64, last: UInt64, from holes: [SequenceHole]) -> [SequenceHole] {
        var result: [SequenceHole] = []
        for hole in holes {
            if !hole.overlaps(first: first, last: last) {
                result.append(hole)
                continue
            }
            if hole.first < first { result.append(SequenceHole(first: hole.first, last: first - 1)) }
            if hole.last > last { result.append(SequenceHole(first: last + 1, last: hole.last)) }
        }
        return result.count > maxHoles ? Array(result.suffix(maxHoles)) : result
    }

    public mutating func forget(_ deviceID: String) {
        marks[deviceID] = nil
    }

    /// Takes one device's mark from a copy that read ahead, leaving everything else as it is now.
    public mutating func adoptMark(of deviceID: String, from other: SyncHighWater) {
        marks[deviceID] = other.marks[deviceID]
    }

    public mutating func pin(_ deviceID: String, _ pin: Pin) {
        var all = pins ?? [:]
        var next = pin
        if let existing = all[deviceID]?.keys, let incoming = pin.keys {
            // Pin PQ keys for the duration of an epoch: never allow a replacement record to strip or substitute them.
            next.keys = incoming.enforcingPostQuantumPin(from: existing)
        }
        all[deviceID] = next
        pins = all
    }

    public mutating func depart(_ deviceID: String) {
        pins?[deviceID] = nil
        departed = (departed ?? []).union([deviceID])
    }

    private mutating func forgetDeviceList() {
        pins = nil
        admitted = nil
        departed = nil
    }

    public mutating func noteAdmission(_ admission: SyncDeviceAbout.Admission) {
        var all = (admitted ?? []).filter { $0.deviceID != admission.deviceID }
        all.append(admission)
        admitted = Array(all.suffix(SyncDeviceAbout.maxAdmissions))
    }
}
