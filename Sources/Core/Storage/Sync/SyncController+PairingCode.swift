// SPDX-License-Identifier: MIT
import Foundation

/// Pairing by a scanned one-time code (ADR 0017). Flow A: a device in the group shows a code, the device that needs the
/// key scans it and writes a request tagged with the code's secret, and the shower allows it with one tap. Flow B: the
/// device that needs the key shows a code beside an untagged request, a device in the group scans it, pins the
/// request by the fingerprint in the code and writes a tagged grant. The secret never leaves memory.
extension SyncController {
    // MARK: Showing a code

    public func showPairingCode() {
        guard !refusesWhileLocked() else { return }
        cancelPairingCode()
        ignored.removeAll()
        do {
            let me = try loadIdentity()
            let layout = SyncFolderLayout(root: env.folder)
            switch try openGroup() {
            case let .ready(group):
                guard isEnabled else {
                    flow = .failed(SyncCopy.pairingNeedsSyncOn(env.deviceKind))
                    return
                }
                try ensurePublishedIdentity(me, in: layout)
                startShowing(.approve, vaultID: group.vault.vaultID, me: me)
            case let .needsKey(vault):
                let request = try SyncJoinRequest(
                    deviceID: me.deviceID, name: me.name, keys: me.keys.publicKeys, vaultID: vault.vaultID,
                    approverKeyID: "", createdAt: env.now()
                ).signed(by: me.keys)
                try FileManager.default.createDirectory(
                    at: layout.device(me.deviceID), withIntermediateDirectories: true
                )
                try SyncFolderService.defaultWriteData(request.serialized(), to: layout.joinRequest(me.deviceID))
                startShowing(.join, vaultID: vault.vaultID, me: me)
            case .empty:
                flow = .failed(SyncCopy.noSyncHere(env.deviceKind))
            }
        } catch {
            flow = .failed(Self.describe(error, device: env.deviceKind))
        }
    }

    /// The History Lock ends any code at once, shown or scanned, without waiting for the next look at the folder.
    public func endPairingCode() {
        let showing = shownOffer != nil || consumedOffer != nil
        guard showing || scannedOffer != nil || pendingScannedOffer != nil else { return }
        cancelPairingCode()
        switch flow {
        case .showingCode, .waitingForPeer, .waitingForApproval, .allowScanned: flow = .codeExpired
        default: break
        }
    }

    /// The code on screen is for this device to join (Flow B), not to add another device (Flow A).
    public var showsCodeToJoin: Bool {
        shownOffer?.role == .join
    }

    private func startShowing(_ role: SyncPairingRole, vaultID: Data, me: SyncIdentity) {
        let now = env.now()
        let offer = SyncPairingOffer.make(
            role: role, vaultID: vaultID, deviceID: me.deviceID, keys: me.keys.publicKeys, now: now
        )
        shownOffer = offer
        shownOfferStartedAt = now
        flow = .showingCode(payload: offer.payload, expiresAt: now.addingTimeInterval(SyncPairingOffer.lifetime))
    }

    func ensurePublishedIdentity(_ me: SyncIdentity, in layout: SyncFolderLayout) throws {
        try Self.ensurePublishedIdentity(me, in: layout)
    }

    nonisolated static func ensurePublishedIdentity(_ me: SyncIdentity, in layout: SyncFolderLayout) throws {
        let expected = SyncPairingTag.fingerprint(of: me.keys.publicKeys)
        let current = SyncSmallFile.read(layout.identity(me.deviceID)).flatMap { try? SyncPublicIdentity.parse($0) }
        if let current, current.deviceID == me.deviceID,
           SyncPairingTag.fingerprint(of: current.keys, matches: expected)
        {
            return
        }
        try FileManager.default.createDirectory(at: layout.device(me.deviceID), withIntermediateDirectories: true)
        let data = try SyncPublicIdentity(deviceID: me.deviceID, name: me.name, keys: me.keys.publicKeys)
            .serialized(signedBy: me.keys)
        try SyncFolderService.defaultWriteData(data, to: layout.identity(me.deviceID))
    }

    /// Forgets every code this device shows or scanned, and takes back the request it wrote for one. Called by Cancel,
    /// Leave, Reset, Pause, the app going away and the History Lock.
    public func cancelPairingCode() {
        if shownOffer?.role == .join || scannedOffer != nil || pendingScannedOffer != nil { withdrawCodeRequest() }
        shownOffer = nil
        shownOfferStartedAt = nil
        consumedOffer = nil
        scannedOffer = nil
        scannedRequest = nil
        scannedAt = nil
        pendingScannedOffer = nil
        pendingScanStartedAt = nil
    }

    /// This device's own request made for a code (tagged in Flow A, addressed to no one in Flow B). Without the code in
    /// memory it can never be finished, and a tagged one could still be allowed with a tap, so it goes.
    private func withdrawCodeRequest() {
        guard let me = identity else { return }
        let url = SyncFolderLayout(root: env.folder).joinRequest(me.deviceID)
        guard let data = SyncSmallFile.read(url), let request = try? SyncJoinRequest.parse(data),
              request.deviceID == me.deviceID,
              request.pairingTag != nil || request.approverKeyID.isEmpty else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// A scanned code's own expiry, judged on this device's clock with the same allowance a scan gets, so the scanner
    /// stops waiting or allowing within minutes of the code running out on the device that showed it.
    private func isPast(_ offer: SyncPairingOffer) -> Bool {
        offer.expiresAt.addingTimeInterval(Self.joinRequestClockSkew) < env.now()
    }

    /// The code this device scanned, judged twice: by the expiry it states, and by this device's own clock since the
    /// scan, so a clock far behind the other device's still ends the wait.
    private func scanHasRunOut() -> Bool {
        guard let offer = scannedOffer else { return true }
        let sinceScan = scannedAt.map { env.now().timeIntervalSince($0) } ?? .infinity
        return isPast(offer) || sinceScan > SyncPairingOffer.lifetime
    }

    func isInsideShownWindow(_ date: Date) -> Bool {
        guard let start = shownOfferStartedAt else { return false }
        let skew = Self.joinRequestClockSkew
        return date >= start.addingTimeInterval(-skew)
            && date <= start.addingTimeInterval(SyncPairingOffer.lifetime + skew)
    }

    /// Ends an expired or locked-out code, then looks for the grant a Flow B code is waiting for.
    func refreshPairingCode(_ layout: SyncFolderLayout) {
        if env.isLocked(),
           shownOffer != nil || consumedOffer != nil || scannedOffer != nil || pendingScannedOffer != nil
        {
            endPairingCode()
            return
        }
        // A grant that arrived before the code ran out is collected even when this look comes after it.
        if shownOffer?.role == .join { collectCodeGrant(layout) }
        if let start = shownOfferStartedAt, env.now() > start.addingTimeInterval(SyncPairingOffer.lifetime) {
            let wasShowing = shownOffer != nil
            cancelPairingCode()
            if wasShowing, case .showingCode = flow { flow = .codeExpired }
            return
        }
        if scannedOffer != nil, scanHasRunOut() {
            cancelPairingCode()
            flow = .codeExpired
            return
        }
        if let pending = pendingScannedOffer {
            resolvePendingScan(pending, layout: layout)
        }
        if shownOffer == nil, scannedOffer == nil, pendingScannedOffer == nil { withdrawCodeRequest() }
    }

    // MARK: The approver's side of Flow A

    /// One device's tagged request becomes a one-tap allow; a second device under the same code cancels it, and after
    /// an Allow takes back the grant if it has not been collected yet.
    func codedJoin(_ requests: [SyncJoinRequest], layout: SyncFolderLayout) -> SyncPendingJoin? {
        let devices = Set(requests.map(\.deviceID))
        if let consumed = consumedOffer, devices.contains(where: { $0 != consumed.joinerID }) {
            if let me = identity {
                try? FileManager.default.removeItem(
                    at: layout.grants(me.deviceID).appendingPathComponent("\(consumed.joinerID).pestogrant")
                )
            }
            refuseSharedCode(devices.union([consumed.joinerID]))
            return nil
        }
        guard shownOffer != nil else { return nil }
        if devices.count > 1 {
            refuseSharedCode(devices)
            return nil
        }
        guard let request = requests.first else { return nil }
        return SyncPendingJoin(
            request: request, words: [], byCode: true, nameInUse: nameInUse(request, layout: layout)
        )
    }

    private func refuseSharedCode(_ devices: Set<String>) {
        ignored.formUnion(devices)
        cancelPairingCode()
        pendingJoin = nil
        flow = .codeScannedTwice
    }

    func nameInUse(_ request: SyncJoinRequest, layout: SyncFolderLayout) -> Bool {
        let name = SyncDeviceName.shown(request.name)
        return Self.publicIdentities(layout).contains {
            $0.deviceID != request.deviceID && SyncDeviceName.shown($0.name) == name
        } || (identity.map { SyncDeviceName.shown($0.name) == name } ?? false)
    }

    // MARK: Scanning a code

    public func joinWithCode(_ text: String) {
        guard !refusesWhileLocked() else { return }
        cancelPairingCode()
        let offer: SyncPairingOffer
        do {
            offer = try SyncPairingOffer.parse(text.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch SyncPairingOffer.ParseError.newerVersion {
            flow = .failed(SyncCopy.codeFromNewerPesto(env.deviceKind))
            return
        } catch {
            flow = .failed(SyncCopy.notAPairingCode(env.deviceKind))
            return
        }
        guard !isPast(offer) else {
            flow = .codeExpired
            return
        }
        do {
            let me = try loadIdentity()
            switch try (offer.role, openGroup()) {
            case let (.approve, .needsKey(vault)):
                try scanApproverCode(offer, vault: vault, me: me)
            case let (.join, .ready(group)):
                guard isEnabled else {
                    flow = .failed(SyncCopy.pairingNeedsSyncOn(env.deviceKind))
                    return
                }
                scanJoinerCode(offer, group: group)
            case (.approve, .ready):
                flow = .failed(SyncCopy.alreadyInSync(env.deviceKind))
            case (.join, .needsKey):
                flow = .failed(SyncCopy.bothNeedTheKey(env.deviceKind))
            case (_, .empty):
                flow = .failed(SyncCopy.noSyncHere(env.deviceKind))
            }
        } catch {
            flow = .failed(Self.describe(error, device: env.deviceKind))
        }
    }

    /// A scan from the iPhone or iPad scanner: a code that cannot be used leaves the flow where it was and returns why,
    /// so the scanner says so in place and keeps scanning. If the code itself is valid and only the peer's folder
    /// file hasn't arrived over iCloud Drive yet, wait calmly in `.waitingForPeer` instead of flashing a scan error.
    @discardableResult
    public func scanPairingCode(_ text: String) -> String? {
        let before = flow
        joinWithCode(text)
        switch flow {
        case let .failed(message):
            if message == SyncCopy.codeDeviceNotFound(env.deviceKind),
               let offer = try? SyncPairingOffer.parse(text.trimmingCharacters(in: .whitespacesAndNewlines))
            {
                pendingScannedOffer = offer
                pendingScanStartedAt = env.now()
                scannedOffer = offer
                scannedAt = env.now()
                flow = .waitingForPeer(role: offer.role)
                return nil
            }
            flow = Self.flowAfterRefusedScan(before)
            return message
        case .codeExpired:
            flow = Self.flowAfterRefusedScan(before)
            return SyncCopy.scannedCodeExpired(env.deviceKind)
        default:
            return nil
        }
    }

    private func resolvePendingScan(_ offer: SyncPairingOffer, layout _: SyncFolderLayout) {
        do {
            let me = try loadIdentity()
            switch try (offer.role, openGroup()) {
            case let (.approve, .needsKey(vault)):
                try scanApproverCode(offer, vault: vault, me: me)
                finishPendingScan(role: offer.role, ready: { if case .waitingForApproval = $0 { true } else { false } })
            case let (.join, .ready(group)):
                guard isEnabled else {
                    cancelPairingCode()
                    flow = .failed(SyncCopy.pairingNeedsSyncOn(env.deviceKind))
                    return
                }
                scanJoinerCode(offer, group: group)
                finishPendingScan(role: offer.role, ready: { if case .allowScanned = $0 { true } else { false } })
            case (.approve, .ready):
                cancelPairingCode()
                flow = .failed(SyncCopy.alreadyInSync(env.deviceKind))
            case (.join, .needsKey):
                cancelPairingCode()
                flow = .failed(SyncCopy.bothNeedTheKey(env.deviceKind))
            case (_, .empty):
                cancelPairingCode()
                flow = .failed(SyncCopy.noSyncHere(env.deviceKind))
            }
        } catch {
            cancelPairingCode()
            flow = .failed(Self.describe(error, device: env.deviceKind))
        }
    }

    /// The scan ended any code this device showed, so that step cannot come back with nothing behind it.
    private static func flowAfterRefusedScan(_ before: SyncFlow) -> SyncFlow {
        switch before {
        case .showingCode, .waitingForPeer, .waitingForApproval, .allowScanned: .idle
        default: before
        }
    }

    private func finishPendingScan(role: SyncPairingRole, ready: (SyncFlow) -> Bool) {
        if ready(flow) {
            pendingScannedOffer = nil
            pendingScanStartedAt = nil
        } else if case let .failed(message) = flow, message == SyncCopy.codeForAnotherSync(env.deviceKind) {
            pendingScannedOffer = nil
            pendingScanStartedAt = nil
        } else {
            flow = .waitingForPeer(role: role)
        }
    }

    private func scanApproverCode(_ offer: SyncPairingOffer, vault: SyncVault, me: SyncIdentity) throws {
        guard vault.vaultID == offer.vaultID else {
            flow = .failed(SyncCopy.codeForAnotherSync(env.deviceKind))
            return
        }
        let layout = SyncFolderLayout(root: env.folder)
        guard let approver = Self.publicIdentities(layout).first(where: {
            $0.deviceID == offer.deviceID && SyncPairingTag.fingerprint(of: $0.keys, matches: offer.fingerprint)
        }) else {
            flow = .failed(SyncCopy.codeDeviceNotFound(env.deviceKind))
            return
        }
        var request = SyncJoinRequest(
            deviceID: me.deviceID, name: me.name, keys: me.keys.publicKeys, vaultID: vault.vaultID,
            approverKeyID: approver.keys.keyID, createdAt: env.now()
        )
        request.pairingTag = SyncPairingTag.forRequest(request, approver: approver.keys, offer: offer)
        try FileManager.default.createDirectory(at: layout.device(me.deviceID), withIntermediateDirectories: true)
        try SyncFolderService.defaultWriteData(
            request.signed(by: me.keys).serialized(),
            to: layout.joinRequest(me.deviceID)
        )
        approverID = approver.deviceID
        scannedOffer = offer
        scannedAt = env.now()
        flow = .waitingForApproval(name: SyncDeviceName.shown(approver.name))
    }

    private func scanJoinerCode(_ offer: SyncPairingOffer, group: SyncGroup) {
        guard group.vault.vaultID == offer.vaultID else {
            flow = .failed(SyncCopy.codeForAnotherSync(env.deviceKind))
            return
        }
        let layout = SyncFolderLayout(root: env.folder)
        guard let data = SyncSmallFile.read(layout.joinRequest(offer.deviceID)),
              let request = try? SyncJoinRequest.parse(data), request.deviceID == offer.deviceID,
              request.approverKeyID.isEmpty, request.pairingTag == nil, request.vaultID == offer.vaultID.hexString,
              SyncPairingTag.fingerprint(of: request.keys, matches: offer.fingerprint),
              Self.isFresh(request, now: env.now()) else
        {
            flow = .failed(SyncCopy.codeDeviceNotFound(env.deviceKind))
            return
        }
        scannedOffer = offer
        scannedRequest = request
        scannedAt = env.now()
        flow = .allowScanned(name: request.displayName, nameInUse: nameInUse(request, layout: layout))
    }

    /// The one tap after scanning the code of a device that needs the key: seals the key to the request the code
    /// pinned,
    /// with a tag only the holder of the code's secret could make.
    public func allowScanned() {
        guard let offer = scannedOffer, let request = scannedRequest, let me = identity else { return }
        guard !env.isLocked() else { return endPairingCode() }
        let runOut = scanHasRunOut()
        cancelPairingCode()
        guard !runOut else {
            flow = .codeExpired
            return
        }
        let layout = SyncFolderLayout(root: env.folder)
        do {
            guard case let .ready(group) = try openGroup(), group.vault.vaultID == offer.vaultID else {
                flow = .failed(SyncCopy.syncWasReset(env.deviceKind))
                return
            }
            try ensurePublishedIdentity(me, in: layout)
            let grant = try SyncGrant.seal(
                key: group.key, vaultID: group.vault.vaultID, epoch: group.epoch, to: request, approver: me.keys,
                pairing: offer
            )
            try FileManager.default.createDirectory(at: layout.grants(me.deviceID), withIntermediateDirectories: true)
            try SyncFolderService.defaultWriteData(
                grant.serialized(),
                to: layout.grants(me.deviceID).appendingPathComponent("\(request.deviceID).pestogrant")
            )
            service?.noteAdmission(of: request.deviceID, byCode: true)
            flow = .idle
        } catch {
            flow = .failed(Self.describe(error, device: env.deviceKind))
        }
    }

    // MARK: The joiner's side of Flow B

    /// Only a grant whose tag verifies under this device's code is opened, so a vault and grant planted by the folder's
    /// provider (who never saw the code) are ignored.
    private func collectCodeGrant(_ layout: SyncFolderLayout) {
        guard let offer = shownOffer, let me = identity,
              case let .needsKey(vault) = try? openGroup(), vault.vaultID == offer.vaultID else { return }
        for id in layout.deviceIDs() where id != me.deviceID {
            let url = layout.grants(id).appendingPathComponent("\(me.deviceID).pestogrant")
            guard let data = SyncSmallFile.read(url), let grant = try? SyncGrant.parse(data),
                  SyncPairingTag.verifies(grant, joiner: me.keys.publicKeys, offer: offer) else { continue }
            do {
                let opened = try grant.open(
                    device: me.keys, deviceID: me.deviceID, vaultID: vault.vaultID, expectedApprover: grant.approver
                )
                guard vault.accepts(opened.key) else { throw SyncError.wrongKey }
                try env.keyStore.saveSyncKey(opened.key, vaultID: vault.vaultID, epoch: opened.epoch)
                cancelPairingCode()
                if isEnabled {
                    flow = .idle
                    Task { await syncNow() }
                } else {
                    Task { await turnOn() }
                }
            } catch {
                cancelPairingCode()
                flow = .failed(SyncCopy.grantDidNotOpen(env.deviceKind))
            }
            return
        }
    }
}

extension SyncJoinRequest {
    var displayName: String {
        SyncDeviceName.shown(name)
    }
}
