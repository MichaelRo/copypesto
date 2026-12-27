// SPDX-License-Identifier: MIT
import Foundation
import os

private let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "SyncDevices")

/// Devices in This Sync (ADR 0017). A device is listed only once its record opened under the current key with a valid
/// signature (`SyncGroup.devices`); it is then pinned in the sealed high-water record, so a provider that hides its
/// files cannot hide it from the list, only make it "vanished". Kind and "added by" come only from details files that
/// open under the keys of a verified record.
extension SyncFolderService {
    /// A Mac that used Leave Sync takes its folder, and so its log, with it, but its clips are still here: this Mac
    /// takes them over so that the Macs that join later get them. Only a Mac whose signed `left` marker verified
    /// (either earlier in `noteDepartures` or here against its pinned keys) and whose folder is gone counts; an
    /// unsigned or forged marker never clears its high-water mark.
    func adoptClipsOfMacsThatLeft(_ current: SyncGroup) async throws {
        let trackedDevices = Set(water.marks.keys)
        guard !trackedDevices.isEmpty else { return }
        let alreadyDeparted = water.departed ?? []
        let scan = await Self.scanDeparturesOffMain(
            layout: layout, trackedDevices: trackedDevices, alreadyDeparted: alreadyDeparted
        )
        guard !scan.candidates.isEmpty else { return }
        let gone = Set(scan.candidates.filter { device in
            if alreadyDeparted.contains(device) { return true }
            guard let marker = scan.markers[device], let keys = water.pins?[device]?.keys else { return false }
            return SyncDeparture.verifies(
                marker, vaultID: current.vault.vaultID, epoch: current.epoch, deviceID: device, keys: keys
            )
        })
        guard !gone.isEmpty else { return }
        try await storage.adoptClips(fromDevices: gone)
        for device in gone {
            water.depart(device)
            water.forget(device)
        }
        saveWater()
    }

    private struct DepartureScan {
        let candidates: Set<String>
        let markers: [String: Data]
    }

    @concurrent
    private static func scanDeparturesOffMain(
        layout: SyncFolderLayout, trackedDevices: Set<String>, alreadyDeparted: Set<String>
    ) async
    -> DepartureScan {
        let present = Set(layout.deviceIDs())
        let candidates = trackedDevices.intersection(layout.leftDeviceIDs()).subtracting(present)
        guard !candidates.isEmpty else { return DepartureScan(candidates: [], markers: [:]) }
        var markers: [String: Data] = [:]
        for id in candidates.subtracting(alreadyDeparted) {
            if let data = SyncSmallFile.read(layout.leftMarker(id)) {
                markers[id] = data
            }
        }
        return DepartureScan(candidates: candidates, markers: markers)
    }

    /// Reads and writes the files off the main actor, then lists on it.
    func listDevices(_ current: SyncGroup) async {
        let files = await Self.exchangeDeviceFiles(
            context: makeWriteContext(found: current),
            kind: deviceKind,
            admitted: water.admitted ?? [],
            pinnedKeys: (water.pins ?? [:]).compactMapValues(\.keys)
        )
        guard !isStopped, !Task.isCancelled else { return }
        publishDevices(current, files)
    }

    private func publishDevices(_ current: SyncGroup, _ files: DeviceFiles) {
        notePins(current, files.abouts)
        noteDepartures(current, files.markers)
        saveWater()
        let departed = water.departed ?? []
        let present = Set(current.devices.map(\.deviceID))
        let pins = (water.pins ?? [:]).filter { !departed.contains($0.key) }
        let entries: [SyncDeviceEntry] = pins.map { id, pin in
            let isMe = id == identity.deviceID
            let approver = pin.addedBy.flatMap { approver in
                pins[approver].map {
                    SyncDeviceEntry.Admission(
                        approverName: $0.name, approverIsThisDevice: approver == identity.deviceID,
                        byCode: pin.addedByCode ?? false
                    )
                }
            }
            return SyncDeviceEntry(
                id: id, name: pin.name, kind: isMe ? deviceKind : pin.kind.flatMap(SyncDeviceKind.init(rawValue:)),
                isThisDevice: isMe, firstSeen: pin.firstSeen,
                lastChange: isMe ? nil : mark(id, current)?.lastChange.map { min($0, now()) },
                hasReceived: !isMe && mark(id, current) != nil,
                isVanished: !present.contains(id), hasDetails: isMe || files.abouts[id] != nil, addedBy: approver
            )
        }
        .sorted { lhs, rhs in
            if lhs.isThisDevice != rhs.isThisDevice { return lhs.isThisDevice }
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }
        onDevicesChange?(SyncDeviceEntry.markingSharedNames(entries))
    }

    private func mark(_ deviceID: String, _ current: SyncGroup) -> SyncHighWater.Mark? {
        water.mark(for: deviceID).flatMap { $0.epoch == current.epoch ? $0 : nil }
    }

    /// Pins every verified record, with what the verified details files say.
    private func notePins(_ current: SyncGroup, _ abouts: [String: SyncDeviceAbout]) {
        var admittedBy: [String: (approver: String, admission: SyncDeviceAbout.Admission)] = [:]
        for (approver, about) in abouts {
            for admission in about.admitted where admission.deviceID != approver {
                if let known = admittedBy[admission.deviceID], known.admission.at <= admission.at { continue }
                admittedBy[admission.deviceID] = (approver, admission)
            }
        }
        for record in current.devices where !(water.departed ?? []).contains(record.deviceID) {
            let old = water.pins?[record.deviceID]
            let added = admittedBy[record.deviceID]
            water.pin(record.deviceID, SyncHighWater.Pin(
                name: SyncDeviceName.shown(record.name),
                kind: abouts[record.deviceID]?.kind ?? old?.kind,
                firstSeen: old?.firstSeen ?? now(),
                addedBy: added?.approver ?? old?.addedBy,
                addedByCode: added?.admission.byCode ?? old?.addedByCode,
                keys: record.keys
            ))
            if water.pins?[record.deviceID]?.keys != record.keys {
                logger.warning(
                    "Ignored post-quantum key change for device \(record.deviceID, privacy: .public) in current epoch"
                )
            }
        }
    }

    /// Only a marker signed by the device's own keys removes it: anyone with the folder can create the file.
    private func noteDepartures(_ current: SyncGroup, _ markers: [String: Data]) {
        for (id, marker) in markers where id != identity.deviceID {
            guard let keys = water.pins?[id]?.keys, SyncDeparture.verifies(
                marker, vaultID: current.vault.vaultID, epoch: current.epoch, deviceID: id, keys: keys
            ) else { continue }
            water.depart(id)
        }
    }

    struct DeviceFiles {
        var abouts: [String: SyncDeviceAbout] = [:]
        var markers: [String: Data] = [:]
    }

    /// Writes this device's details file when what is on disk says something else, then reads everyone's. Comparing
    /// with the disk, not with memory, keeps a relaunch from uploading an unchanged file.
    @concurrent
    static func exchangeDeviceFiles(
        context: WriteContext,
        kind: SyncDeviceKind,
        admitted: [SyncDeviceAbout.Admission],
        pinnedKeys: [String: SyncDevicePublicKeys] = [:]
    ) async
    -> DeviceFiles {
        let found = context.found
        let me = context.identity.deviceID
        var files = DeviceFiles()
        for record in found.devices {
            var effectiveRecord = record
            if let pinned = pinnedKeys[record.deviceID] {
                effectiveRecord.keys = record.keys.enforcingPostQuantumPin(from: pinned)
            }
            guard let data = SyncSmallFile.read(context.layout.about(record.deviceID)),
                  let about = try? SyncDeviceAbout.open(
                      data, syncKey: found.key, vaultID: found.vault.vaultID, epoch: found.epoch,
                      signer: effectiveRecord
                  ) else { continue }
            files.abouts[record.deviceID] = about
        }
        let mine = SyncDeviceAbout(
            deviceID: me, kind: kind.rawValue, epoch: found.epoch, createdAt: context.now(), admitted: admitted
        )
        if files.abouts[me]?.says(sameAs: mine) != true {
            do {
                let url = context.layout.about(me)
                let sealed = try mine.sealed(
                    syncKey: found.key, vaultID: found.vault.vaultID, signedBy: context.identity.keys
                )
                #if os(macOS)
                try context.folderProbe.willWrite(url)
                try context.folderProbe.write(sealed, to: url)
                #else
                try await runCoordinated {
                    try context.folderProbe.willWrite(url)
                    try context.folderProbe.write(sealed, to: url, presenter: context.filePresenter)
                }
                #endif
                files.abouts[me] = mine
            } catch {
                logger.error("This device's details were not written: \(String(describing: error), privacy: .public)")
            }
        }
        for id in context.layout.leftDeviceIDs() {
            files.markers[id] = SyncSmallFile.read(context.layout.leftMarker(id))
        }
        return files
    }

    /// The controller allowed a device: this device's details file says so on the next pass.
    public func noteAdmission(of deviceID: String, byCode: Bool) {
        water.noteAdmission(.init(deviceID: deviceID, byCode: byCode, at: now()))
        saveWater()
        scheduleSoon()
    }

    /// Cryptographic same-key self-retirement after a reinstall where Keychain device keys survived under a new
    /// `deviceID` (ADR 0017). Only retires an older record carrying this exact device's public keys once its entire
    /// log and `head.pestohead` have been ingested with no gaps and no activity after this install was created:
    /// adopts its clips, flushes them into this device's log, writes a signed `left/<oldID>` marker, and removes the
    /// old device folder so peers cleanly drop the duplicate entry.
    func retirePreviousInstallsIfReady(_ current: SyncGroup) async throws {
        guard let ownRecord = current.devices.first(where: { $0.deviceID == identity.deviceID }) else { return }
        let alreadyDeparted = water.departed ?? []
        let candidates = current.devices.filter { record in
            record.deviceID != identity.deviceID
                && record.keys == identity.keys.publicKeys
                && !alreadyDeparted.contains(record.deviceID)
                && (record.createdAt < ownRecord.createdAt
                    || (record.createdAt == ownRecord.createdAt && record.deviceID < ownRecord.deviceID))
        }
        guard !candidates.isEmpty else { return }
        let trust = current.trust(pinnedKeys: pinnedKeys)
        for oldRecord in candidates {
            let oldID = oldRecord.deviceID
            let mark = self.mark(oldID, current)
            guard mark?.holes?.isEmpty != false else { continue }
            let readSequence = mark?.sequence ?? 0
            let check = RetirementCheck(
                oldID: oldID, readSequence: readSequence, ownCreatedAt: ownRecord.createdAt,
                found: current, trust: trust, layout: layout, isReadable: isReadable
            )
            let ready = await Self.isPreviousInstallReadyToRetireOffMain(check)
            guard !isStopped, !Task.isCancelled else { return }
            guard ready else { continue }
            try await storage.adoptClips(fromDevices: [oldID])
            try await write(current)
            guard !isStopped, !Task.isCancelled else { return }
            // Never delete `devices/<oldID>/` if any adopted or pending-analysis clips remain unflushed.
            guard try await !storage.hasPendingSyncRows() else { continue }
            let signature = try SyncDeparture.signed(
                vaultID: current.vault.vaultID, epoch: current.epoch, deviceID: oldID, by: identity.keys
            )
            let writeContext = makeWriteContext(found: current)
            try await Self.writeSelfRetirementOffMain(oldID: oldID, signature: signature, context: writeContext)
            water.depart(oldID)
            water.forget(oldID)
            saveWater()
            logger.info("Retired previous install \(oldID, privacy: .public) holding the same device keys")
        }
    }

    private struct RetirementCheck {
        let oldID: String
        let readSequence: UInt64
        let ownCreatedAt: Date
        let found: SyncGroup
        let trust: SyncTrust
        let layout: SyncFolderLayout
        let isReadable: @Sendable (URL) -> Bool
    }

    @concurrent
    private static func isPreviousInstallReadyToRetireOffMain(_ check: RetirementCheck) async -> Bool {
        let logDir = check.layout.log(check.oldID)
        let logDirExists = FileManager.default.fileExists(atPath: logDir.path)
        if logDirExists {
            let entries = (try? FileManager.default.contentsOfDirectory(atPath: logDir.path)) ?? []
            let placeholders = entries.filter { $0.hasSuffix(".icloud") }
            if !placeholders.isEmpty {
                for name in placeholders {
                    let placeholderURL = logDir.appendingPathComponent(name)
                    try? FileManager.default.startDownloadingUbiquitousItem(at: placeholderURL)
                }
                return false
            }
        }
        let pending = await pendingSegmentsOffMain(
            logDirectory: logDir, after: check.readSequence, holes: []
        )
        guard pending.isEmpty else { return false }
        let headURL = check.layout.head(check.oldID)
        let placeholderURL = headURL.deletingLastPathComponent()
            .appendingPathComponent(".\(headURL.lastPathComponent).icloud")
        let headExists = FileManager.default.fileExists(atPath: headURL.path)
            || FileManager.default.fileExists(atPath: placeholderURL.path)
        // Never retire without a verified head file: on a fresh iCloud mount, `device.pestodev` can enumerate before
        // `log/` and `head.pestohead` finish downloading.
        guard headExists else { return false }
        // Call `SyncSmallFile.read` first so an evicted `.head.pestohead.icloud` triggers download instead of stalling.
        guard let data = SyncSmallFile.read(headURL),
              check.isReadable(headURL),
              let head = try? SyncHead.open(
                  data, syncKey: check.found.key, trust: check.trust,
                  deviceID: check.oldID, epoch: check.found.epoch
              ) else { return false }
        guard head.writtenAt <= check.ownCreatedAt else { return false }
        return check.readSequence >= head.lastSequence
    }

    @concurrent
    private static func writeSelfRetirementOffMain(
        oldID: String,
        signature: Data,
        context: WriteContext
    ) async throws {
        try Task.checkCancellation()
        let marker = context.layout.leftMarker(oldID)
        let folder = context.layout.device(oldID)
        #if os(macOS)
        try FileManager.default.createDirectory(
            at: marker.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try context.folderProbe.willWrite(marker)
        try context.folderProbe.write(signature, to: marker)
        if FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
        #else
        try await runCoordinated {
            try FileManager.default.createDirectory(
                at: marker.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try context.folderProbe.willWrite(marker)
            try context.folderProbe.write(signature, to: marker, presenter: context.filePresenter)
            if FileManager.default.fileExists(atPath: folder.path) {
                try FileManager.default.removeItem(at: folder)
            }
        }
        #endif
    }
}
