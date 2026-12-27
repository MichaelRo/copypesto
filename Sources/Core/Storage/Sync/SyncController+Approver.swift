// SPDX-License-Identifier: MIT
import Foundation

/// A device in the sync folder that can be asked for the key. The name is its own claim; the words prove who answers.
public struct SyncApprover: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String

    /// Two devices that call themselves the same are told apart by the end of their ids.
    static func list(_ devices: [SyncPublicIdentity]) -> [SyncApprover] {
        let names = Dictionary(grouping: devices) { SyncDeviceName.shown($0.name) }
        return names.flatMap { name, sharing in
            sharing.map {
                SyncApprover(
                    id: $0.deviceID, name: sharing.count == 1 ? name : "\(name) (\($0.deviceID.suffix(4).uppercased()))"
                )
            }
        }.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }
}

public extension SyncController {
    /// Asks the one other device in the folder, or lets the person pick when there are several: the request is made for
    /// one device's keys, so only that device can answer it.
    func askAnotherMac() {
        guard !refusesWhileLocked() else { return }
        do {
            let me = try loadIdentity()
            guard case .needsKey = try openGroup() else { return }
            let others = Self.publicIdentities(SyncFolderLayout(root: env.folder))
                .filter { $0.deviceID != me.deviceID }
            if let only = others.first, others.count == 1 { return askForKey(from: only.deviceID) }
            guard !others.isEmpty else {
                flow = .failed(SyncCopy.noOtherDevice(env.deviceKind))
                return
            }
            flow = .chooseApprover(SyncApprover.list(others))
        } catch {
            flow = .failed(Self.describe(error, device: env.deviceKind))
        }
    }

    func askForKey(from approverDeviceID: String) {
        guard !refusesWhileLocked() else { return }
        do {
            let me = try loadIdentity()
            let layout = SyncFolderLayout(root: env.folder)
            guard case let .needsKey(vault) = try openGroup() else { return }
            guard let approver = Self.publicIdentities(layout).first(where: {
                $0.deviceID == approverDeviceID && $0.deviceID != me.deviceID
            }) else {
                flow = .failed(SyncCopy.noOtherDevice(env.deviceKind))
                return
            }
            let request = try SyncJoinRequest(
                deviceID: me.deviceID, name: me.name, keys: me.keys.publicKeys, vaultID: vault.vaultID,
                approverKeyID: approver.keys.keyID, createdAt: env.now()
            ).signed(by: me.keys)
            try FileManager.default.createDirectory(at: layout.device(me.deviceID), withIntermediateDirectories: true)
            try SyncFolderService.defaultWriteData(request.serialized(), to: layout.joinRequest(me.deviceID))
            approverID = approver.deviceID
            expectedApproverKeys = approver.keys
            flow = .pairing(words: request.pairingWords(approver: approver.keys), approver: approver.name)
        } catch {
            flow = .failed(Self.describe(error, device: env.deviceKind))
        }
    }
}
