// SPDX-License-Identifier: MIT
import Foundation
import os

private let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "SyncDevices")

/// Devices in This Sync (ADR 0122). A device is listed only once its record opened under the current key with a valid
/// signature (`SyncGroup.devices`); it is then pinned in the sealed high-water record, so a provider that hides its
/// files cannot hide it from the list, only make it "vanished". Kind and "added by" come only from details files that
/// open under the keys of a verified record.
extension SyncFolderService {
    func publishDevices(_ current: SyncGroup) {
        let left = layout.leftDeviceIDs()
        let present = Set(current.devices.map(\.deviceID))
        var abouts: [String: SyncDeviceAbout] = [:]
        for record in current.devices {
            guard let data = SyncSmallFile.read(layout.about(record.deviceID)),
                  let about = try? SyncDeviceAbout.open(
                      data, syncKey: current.key, vaultID: current.vault.vaultID, epoch: current.epoch, signer: record
                  ) else { continue }
            abouts[record.deviceID] = about
        }
        var admittedBy: [String: (approver: String, admission: SyncDeviceAbout.Admission)] = [:]
        for (approver, about) in abouts {
            for admission in about.admitted where admission.deviceID != approver {
                if let known = admittedBy[admission.deviceID], known.admission.at <= admission.at { continue }
                admittedBy[admission.deviceID] = (approver, admission)
            }
        }
        for record in current.devices {
            let old = water.pins?[record.deviceID]
            let added = admittedBy[record.deviceID]
            water.pin(record.deviceID, SyncHighWater.Pin(
                name: SyncDeviceName.shown(record.name),
                kind: abouts[record.deviceID]?.kind ?? old?.kind,
                firstSeen: old?.firstSeen ?? now(),
                addedBy: added?.approver ?? old?.addedBy,
                addedByCode: added?.admission.byCode ?? old?.addedByCode
            ))
        }
        for id in (water.pins ?? [:]).keys where !present.contains(id) && left.contains(id) {
            water.forget(id)
        }
        saveWater()

        let pins = water.pins ?? [:]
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
                lastChange: isMe ? nil : water.mark(for: id)?.lastChange.map { min($0, now()) },
                isVanished: !present.contains(id), hasDetails: isMe || abouts[id] != nil, addedBy: approver
            )
        }
        .sorted { lhs, rhs in
            if lhs.isThisDevice != rhs.isThisDevice { return lhs.isThisDevice }
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }
        onDevicesChange?(SyncDeviceEntry.markingSharedNames(entries))
    }

    /// Writes this device's details file when what it says changed in this run, or it is missing.
    func writeAboutIfNeeded(_ current: SyncGroup) {
        let about = SyncDeviceAbout(
            deviceID: identity.deviceID, kind: deviceKind.rawValue, epoch: current.epoch, createdAt: now(),
            admitted: water.admitted ?? []
        )
        let said = WrittenAbout(epoch: about.epoch, kind: about.kind, admitted: about.admitted)
        let url = layout.about(identity.deviceID)
        guard writtenAbout != said || !FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try about.sealed(syncKey: current.key, vaultID: current.vault.vaultID, signedBy: identity.keys)
                .write(to: url, options: .atomic)
            writtenAbout = said
        } catch {
            logger.error("This device's details were not written: \(String(describing: error), privacy: .public)")
        }
    }

    /// The controller allowed a device: this device's details file says so on the next pass.
    public func noteAdmission(of deviceID: String, byCode: Bool) {
        water.noteAdmission(.init(deviceID: deviceID, byCode: byCode, at: now()))
        saveWater()
        scheduleSoon()
    }

    struct WrittenAbout: Equatable {
        var epoch: UInt32
        var kind: String
        var admitted: [SyncDeviceAbout.Admission]
    }
}
