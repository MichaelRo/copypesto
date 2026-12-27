// SPDX-License-Identifier: MIT
import Foundation

/// The approver's side of a join: the request it finds in the folder, by words or by a code, and its answer.
public extension SyncController {
    /// Whoever gets the sync key can read the synced clips, so nothing that turns sync on or lets a device in happens
    /// while the history is locked (ADR 0003).
    internal func refusesWhileLocked() -> Bool {
        guard env.isLocked() else { return false }
        lastFailureRetryAction = .none
        lastFailureCanReset = false
        flow = .failed(SyncCopy.historyLocked(env.deviceKind))
        return true
    }

    /// The key is made either way; a history that locked meanwhile shows it later, through Show Recovery Key.
    internal func showNewRecoveryKey(_ key: String) {
        flow = env.isLocked() ? .idle : .recoveryKey(key)
    }

    /// Takes down what must not stay on screen behind the History Lock: a pairing code, the devices that can be asked
    /// and a recovery key,
    /// shown or being typed.
    func historyDidLock() {
        endPairingCode()
        switch flow {
        case .recoveryKey, .enterRecoveryKey, .chooseApprover: flow = .idle
        default: break
        }
    }

    internal func findJoinRequest(_ layout: SyncFolderLayout) -> SyncPendingJoin? {
        guard let me = identity else { return nil }
        let liveOffer = shownOffer?.role == .approve ? shownOffer : nil
        let codeOffer = liveOffer ?? consumedOffer?.offer
        var byWords: SyncJoinRequest?
        var byCode: [SyncJoinRequest] = []
        for id in layout.deviceIDs() where id != me.deviceID {
            guard let data = SyncSmallFile.read(layout.joinRequest(id)),
                  let request = try? SyncJoinRequest.parse(data),
                  request.approverKeyID == me.keys.publicKeys.keyID, !ignored.contains(request.deviceID),
                  Self.isFresh(request, now: env.now()) else { continue }
            if request.pairingTag != nil {
                guard let codeOffer else { continue }
                // A planted file can carry any tag. Every one is checked (an HMAC costs microseconds), so planted files
                // that sort first cannot crowd out the real request; a bad tag is ignored, never counted against the
                // code.
                if SyncPairingTag.verifies(request, approver: me.keys.publicKeys, offer: codeOffer),
                   isInsideShownWindow(request.createdAt) { byCode.append(request) }
                continue
            }
            // Right after a one-tap Allow the person expects no words; a word request then waits for the code to end.
            guard consumedOffer == nil else { continue }
            guard byWords == nil, !hasCurrentGrant(for: request, in: layout, by: me.deviceID) else { continue }
            byWords = request
        }
        if let pending = codedJoin(byCode, layout: layout) { return pending }
        guard let request = byWords else { return nil }
        let words = pairingWords[request.signature] ?? request.pairingWords(approver: me.keys.publicKeys)
        if pairingWords.count >= 16 { pairingWords.removeAll() }
        pairingWords[request.signature] = words
        return SyncPendingJoin(request: request, words: words, nameInUse: nameInUse(request, layout: layout))
    }

    func allow(_ pending: SyncPendingJoin) {
        guard let me = identity else { return }
        if refusesWhileLocked() {
            pendingJoin = nil
            return
        }
        let layout = SyncFolderLayout(root: env.folder)
        if pending.byCode {
            guard let offer = shownOffer, SyncPairingTag.verifies(
                pending.request,
                approver: me.keys.publicKeys,
                offer: offer
            ) else {
                pendingJoin = nil
                flow = .codeExpired
                return
            }
        }
        do {
            guard case let .ready(group) = try openGroup() else { return }
            try ensurePublishedIdentity(me, in: layout)
            let grant = try SyncGrant.seal(
                key: group.key, vaultID: group.vault.vaultID, epoch: group.epoch, to: pending.request, approver: me.keys
            )
            try FileManager.default.createDirectory(at: layout.grants(me.deviceID), withIntermediateDirectories: true)
            try SyncFolderService.defaultWriteData(
                grant.serialized(),
                to: layout.grants(me.deviceID).appendingPathComponent("\(pending.request.deviceID).pestogrant")
            )
            pendingJoin = nil
            service?.noteAdmission(of: pending.request.deviceID, byCode: pending.byCode)
            if pending.byCode, let offer = shownOffer {
                consumedOffer = (offer, pending.request.deviceID)
                shownOffer = nil
                flow = .idle
            }
        } catch {
            flow = .failed(Self.describe(error, device: env.deviceKind))
        }
    }

    func deny(_ pending: SyncPendingJoin) {
        ignored.insert(pending.request.deviceID)
        pendingJoin = nil
        if pending.byCode {
            cancelPairingCode()
            if case .showingCode = flow { flow = .idle }
        }
    }

    private func hasCurrentGrant(
        for request: SyncJoinRequest, in layout: SyncFolderLayout, by approverID: String
    )
    -> Bool {
        let url = layout.grants(approverID).appendingPathComponent("\(request.deviceID).pestogrant")
        guard let data = SyncSmallFile.read(url),
              let grant = try? SyncGrant.parse(data),
              case let .ready(group) = try? openGroup(),
              grant.vaultID == request.vaultID,
              grant.epoch == group.epoch else { return false }
        return grant.verifySignature(against: group.trust, deviceID: approverID)
    }
}
