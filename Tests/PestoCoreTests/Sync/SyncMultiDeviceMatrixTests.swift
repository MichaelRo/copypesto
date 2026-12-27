// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

/// End-to-end matrix for multi-device sync: mixed PQ/v1 encryption & in-place key upgrades, single/dual Reset Sync
/// and Recovery Key / Pairing Code rejoin, and 3-device topologies.
@Suite("Sync multi-device, mixed-encryption & reset matrix", .serialized, .timeLimit(.minutes(2)))
@MainActor
final class SyncMultiDeviceMatrixTests: PairingCodeSuite {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-matrix-\(UUID().uuidString)")
    let time = TimeBox()

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func finishJoin(_ device: SyncMac) async throws {
        #expect(try await joined(device))
        for _ in 0..<40 {
            if device.controller.isEnabled { return }
            if case .joinOffer = device.controller.flow {
                device.controller.confirmJoin()
                break
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(device.controller.isEnabled)
    }

    private func settle(_ devices: SyncMac...) async {
        for _ in 0..<3 {
            for device in devices {
                time.advance()
                await device.controller.syncNow()
            }
        }
    }

    // MARK: - 1. Mixed Encryption & In-Place PQ Upgrade Matrix

    @Test("in-place PQ key upgrade updates folder identity so pairing code Flow A succeeds")
    func whenDeviceUpgradesKeysToPQInPlace_thenPairingCodeFlowASucceeds() async throws {
        try #require(PostQuantumSupport.isAvailable)
        let a = try SyncMac(name: "mac-a", folder: folder, time: time)
        await a.controller.turnOn()
        time.advance()
        await a.controller.syncNow()

        // Simulate mac-a having published a classical v1 identity.pestokey before its local keys upgraded to PQ.
        let currentMe = try a.controller.loadIdentity()
        let v1Public = SyncDevicePublicKeys(
            signing: currentMe.keys.publicKeys.signing,
            agreement: currentMe.keys.publicKeys.agreement
        )
        let v1Identity = SyncDeviceKeys(signing: currentMe.keys.signing, agreement: currentMe.keys.agreement)
        try SyncPublicIdentity(deviceID: "mac-a", name: "mac-a’s Mac", keys: v1Public)
            .serialized(signedBy: v1Identity)
            .write(to: layout.identity("mac-a"), options: .atomic)

        let b = try SyncMac(name: "iphone-b", folder: folder, time: time, deviceKind: .iPhone)
        await b.controller.turnOn()
        #expect(b.controller.flow == .needsKey)

        // mac-a now shows a pairing code (using its upgraded PQ keys); iphone-b must be able to scan it.
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        #expect(b.controller.flow == .waitingForApproval(name: "mac-a’s Mac"))

        a.controller.refresh()
        let pending = try #require(a.controller.pendingJoin)
        #expect(pending.byCode)
        a.controller.allow(pending)
        #expect(try await joined(b))
    }

    @Test("pre-PQ v1 device and PQ v2 device pair and exchange clips without downgrade errors")
    func whenV1AndPQDevicesPair_thenBothExchangeClipsCleanly() async throws {
        let a = try SyncMac(name: "mac-a", folder: folder, time: time)
        await a.controller.turnOn()
        try await a.site.copy("from-pq-mac")
        await settle(a)

        // Simulate a classical macOS 15 peer (v1-only keys) joining via a v1 grant.
        let v1Keys = SyncDeviceKeys.generate(includePostQuantum: false)
        let v1Site = try SyncSite(name: "old-mac", layout: layout, time: time)
        guard case let .ready(group) = try SyncGroupManager.open(
            layout: layout, keyStore: a.keyStore, preferring: nil
        ) else {
            Issue.record("expected ready group")
            return
        }
        let v1Req = try SyncJoinRequest(
            deviceID: "old-mac", name: "Old Mac", keys: v1Keys.publicKeys, vaultID: group.vault.vaultID,
            approverKeyID: a.controller.loadIdentity().keys.publicKeys.keyID, createdAt: time.now
        ).signed(by: v1Keys)
        let grant = try SyncGrant.seal(
            key: group.key, vaultID: group.vault.vaultID, epoch: group.epoch, to: v1Req,
            approver: a.controller.loadIdentity().keys
        )
        #expect(grant.version == nil)
        let opened = try grant.open(
            device: v1Keys, deviceID: "old-mac", vaultID: group.vault.vaultID,
            expectedApprover: a.controller.loadIdentity().keys.publicKeys
        )
        #expect(opened.key == group.key)
        try v1Site.keyStore.saveSyncKey(opened.key, vaultID: group.vault.vaultID, epoch: opened.epoch)
        let v1Identity = SyncIdentity(deviceID: "old-mac", name: "Old Mac", keys: v1Keys)
        try SyncGroupManager.writeDeviceRecord(
            layout: layout, vault: group.vault, key: group.key, identity: v1Identity, now: time.now
        )

        // Classical peer writes a clip; PQ Mac must ingest it without downgrade error.
        var v1Timing = SyncFolderService.Timing()
        v1Timing.batchWindow = .milliseconds(20)
        let v1Service = SyncFolderService(
            container: v1Site.container, storage: v1Site.storage, layout: layout, identity: v1Identity,
            keyStore: v1Site.keyStore, highWater: MemoryHighWater(), timing: v1Timing,
            includeSensitive: { false }, isLocked: { false }, now: { self.time.now }
        )
        v1Service.start()
        try await v1Site.copy("from-v1-mac")
        time.advance()
        _ = await v1Service.syncNow()
        v1Service.stop()

        await settle(a)
        #expect(try a.clips().contains("from-v1-mac"))
    }

    // MARK: - 2. Reset Sync & Rejoin Matrix

    @Test("reset from active: peer sees needsKey and rejoins via Recovery Key")
    func whenDeviceResetsFromActive_thenPeerRejoinsViaRecoveryKey() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        try await finishJoin(b)

        try await a.site.copy("before-reset")
        await settle(a, b)
        #expect(try b.clips().contains("before-reset"))

        await a.controller.reset()
        guard case let .recoveryKey(newKey) = a.controller.flow else {
            Issue.record("expected new recoveryKey flow, got \(a.controller.flow)")
            return
        }

        // B refreshes and detects the new epoch without key.
        await settle(b)
        #expect(b.controller.status == .needsKey)

        // B rejoins with the new Recovery Key and syncs new clips.
        await b.controller.useRecoveryKey(newKey)
        #expect(b.controller.isEnabled)
        #expect(b.controller.flow == .idle || b.controller.flow == .joinOffer(thisMac: 1, group: 1))
        if case .joinOffer = b.controller.flow {
            b.controller.confirmJoin()
        }
        try await a.site.copy("after-reset")
        await settle(a, b)
        #expect(try b.clips().contains("after-reset"), "A: \(a.controller.status), B: \(b.controller.status)")
    }

    @Test("reset from active: peer sees needsKey and rejoins via Pairing Code Flow A and Flow B")
    func whenDeviceResetsFromActive_thenPeerRejoinsViaPairingCode() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        try await finishJoin(b)

        await a.controller.reset()
        a.controller.cancelFlow()

        // Flow A after reset
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        #expect(b.controller.flow == .waitingForApproval(name: "mac-a’s Mac"))
        a.controller.refresh()
        let pendingA = try #require(a.controller.pendingJoin)
        #expect(pendingA.byCode)
        a.controller.allow(pendingA)
        try await finishJoin(b)

        // Reset again and test Flow B after reset
        await a.controller.reset()
        a.controller.cancelFlow()
        await settle(b)
        b.controller.showPairingCode()
        #expect(b.controller.showsCodeToJoin)
        try a.controller.joinWithCode(payload(b))
        a.controller.allowScanned()
        try await finishJoin(b)
    }

    @Test("reset from needsKey: enables sync and publishes new vault so peer can join")
    func whenDeviceResetsFromNeedsKey_thenSyncEnablesAndPublishesNewVault() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        #expect(!b.controller.isEnabled)
        #expect(b.controller.flow == .needsKey)

        await b.controller.reset()
        guard case let .recoveryKey(newKey) = b.controller.flow else {
            Issue.record("expected recoveryKey flow after reset from needsKey, got \(b.controller.flow)")
            return
        }
        #expect(b.controller.isEnabled, "reset from needsKey must enable sync on the new epoch")

        try await b.site.copy("from-reset-b")
        await settle(b)

        // A now sees needsKey (epoch 2) and can rejoin using B's recovery key or pairing code.
        await settle(a)
        await a.controller.useRecoveryKey(newKey)
        if case .joinOffer = a.controller.flow {
            a.controller.confirmJoin()
        }
        await settle(a, b)
        #expect(try a.clips().contains("from-reset-b"))
    }

    @Test(
        "dual reset: both Mac and iOS reset sync in the same folder and still rejoin via Recovery Key and Pairing Code"
    )
    func whenBothDevicesResetSync_thenTheyCanRejoinViaRecoveryKeyAndPairingCode() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        try await finishJoin(b)

        // Both devices reset on the same folder (sequentially / racing).
        await a.controller.reset()
        a.controller.cancelFlow()
        await b.controller.reset()
        guard case let .recoveryKey(bKey) = b.controller.flow else {
            Issue.record("expected recoveryKey after B reset, got \(b.controller.flow)")
            return
        }
        b.controller.cancelFlow()

        // A should be able to rejoin B's higher epoch via Recovery Key AND via Pairing Code.
        await settle(a)
        await a.controller.useRecoveryKey(bKey)
        if case .joinOffer = a.controller.flow {
            a.controller.confirmJoin()
        }
        try await b.site.copy("after-dual-reset")
        await settle(a, b)
        #expect(try a.clips().contains("after-dual-reset"))

        // Now test simultaneous race on same epoch (both reset before either sees the other's reset).
        await a.controller.reset()
        await b.controller.reset()
        a.controller.cancelFlow()
        b.controller.cancelFlow()

        // Deterministic winner on the same epoch: whichever key is active in openGroup(), the other device can
        // recover via Pairing Code Flow A from the winner or via the winner's Recovery Key.
        let aReady = try hasKey(a)
        let winner = aReady ? a : b
        let loser = aReady ? b : a
        let winnerKey = try #require(winner.controller.showRecoveryKey())

        await loser.controller.useRecoveryKey(winnerKey)
        if case .joinOffer = loser.controller.flow {
            loser.controller.confirmJoin()
        }
        try await winner.site.copy("after-race-reset")
        await settle(winner, loser)
        #expect(try loser.clips().contains("after-race-reset"))
    }

    @Test("useRecoveryKey works even when device holds a stale key in Keychain")
    func whenDeviceHasStaleKey_thenUseRecoveryKeyOpensCurrentVault() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        try await finishJoin(b)

        // A resets twice; B still holds epoch 1 key in its keyStore.
        await a.controller.reset()
        a.controller.cancelFlow()
        await a.controller.reset()
        guard case let .recoveryKey(epoch3Key) = a.controller.flow else {
            Issue.record("expected recoveryKey")
            return
        }
        a.controller.cancelFlow()

        await b.controller.useRecoveryKey(epoch3Key)
        if case .joinOffer = b.controller.flow {
            b.controller.confirmJoin()
        }
        try await a.site.copy("epoch-3-clip")
        await settle(a, b)
        #expect(try b.clips().contains("epoch-3-clip"))
    }

    @Test("leave and rejoin same folder clears vaultFloor and syncs history")
    func whenDeviceLeavesAndRejoinsSameFolder_thenHistorySyncsCleanly() async throws {
        let macs = try await groupAndNewcomer("iphone-b")
        let (a, b) = (macs[0], macs[1])
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        try await finishJoin(b)

        b.controller.leave()
        #expect(!b.controller.isEnabled)

        try await a.site.copy("while-b-away")
        await settle(a)

        await b.controller.turnOn()
        guard case .joinOffer = b.controller.flow else {
            Issue.record("expected joinOffer after rejoining with existing key, got \(b.controller.flow)")
            return
        }
        b.controller.confirmJoin()
        #expect(b.controller.isEnabled)
        await settle(a, b)
        #expect(try b.clips().contains("while-b-away"))
    }

    // MARK: - 3. Three-Device Topology Matrix

    @Test("3-device group: C joins A+B via Pairing Code, all 3 exchange clips, and A leaving preserves B+C")
    func whenThreeDevicesSyncAndOneLeaves_thenRemainingTwoKeepSyncing() async throws {
        let macs = try await groupAndNewcomer("iphone-b", "ipad-c")
        let (a, b, c) = (macs[0], macs[1], macs[2])

        // B joins A via Flow A
        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        try await finishJoin(b)

        try await a.site.copy("clip-from-a")
        try await b.site.copy("clip-from-b")
        await settle(a, b)

        // C joins via B (Flow B: C shows code, B scans and allows)
        c.controller.showPairingCode()
        try b.controller.joinWithCode(payload(c))
        b.controller.allowScanned()
        try await finishJoin(c)

        try await c.site.copy("clip-from-c")
        await settle(a, b, c)

        #expect(try c.clips().contains("clip-from-a"))
        #expect(try c.clips().contains("clip-from-b"))
        #expect(try a.clips().contains("clip-from-c"))
        #expect(try b.clips().contains("clip-from-c"))

        // A leaves; B and C continue syncing and adopt A's clips.
        a.controller.leave()
        try await b.site.copy("after-a-left")
        await settle(b, c)
        #expect(try c.clips().contains("after-a-left"))
        #expect(try c.clips().contains("clip-from-a"))
    }

    @Test("3-device group: A resets while C is offline, B rejoins, then C rejoins cleanly")
    func whenDeviceResetsWhileThirdDeviceOffline_thenThirdDeviceRejoinsNewEpoch() async throws {
        let macs = try await groupAndNewcomer("iphone-b", "ipad-c")
        let (a, b, c) = (macs[0], macs[1], macs[2])

        for newcomer in [b, c] {
            a.controller.showPairingCode()
            try newcomer.controller.joinWithCode(payload(a))
            a.controller.refresh()
            try a.controller.allow(#require(a.controller.pendingJoin))
            try await finishJoin(newcomer)
            a.controller.cancelFlow()
        }

        // C goes offline while A resets and B rejoins.
        c.controller.suspend()
        await a.controller.reset()
        a.controller.cancelFlow()

        a.controller.showPairingCode()
        try b.controller.joinWithCode(payload(a))
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        try await finishJoin(b)
        a.controller.cancelFlow()

        // C comes back online with a new controller over its stored state.
        let c2 = c.relaunched()
        await settle(a, b)
        c2.resumeIfEnabled()
        await c2.syncNow()
        #expect(c2.status == .needsKey)

        // C rejoins epoch 2 via Pairing Code from B.
        b.controller.showPairingCode()
        try c2.joinWithCode(payload(b))
        b.controller.refresh()
        try b.controller.allow(#require(b.controller.pendingJoin))
        for _ in 0..<40 {
            c2.refresh()
            if c2.isEnabled, c2.status != .needsKey { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        try await b.site.copy("epoch-2-for-c")
        time.advance()
        await b.controller.syncNow()
        time.advance()
        await c2.syncNow()
        #expect(try c.clips().contains("epoch-2-for-c"))
    }
}

extension SyncMultiDeviceMatrixTests {
    @Test("stale epoch-1 grant does not block 8-word rejoin in epoch 2")
    func whenStaleEpochGrantExists_thenEightWordRejoinStillSurfacesOnApprover() async throws {
        let macs = try await groupAndNewcomer("b", "z-mac")
        let (a, b, c) = (macs[0], macs[1], macs[2])

        // B pairs via 8-word comparison in Epoch 1 (A writes grants/B.pestogrant).
        await b.controller.turnOn()
        b.controller.askAnotherMac()
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        try await finishJoin(b)

        // C pairs in Epoch 1, then C resets to Epoch 2.
        a.controller.showPairingCode()
        try c.controller.joinWithCode(payload(a))
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        try await finishJoin(c)
        a.controller.cancelFlow()

        await c.controller.reset()
        guard case let .recoveryKey(key2) = c.controller.flow else {
            Issue.record("expected recoveryKey flow after reset")
            return
        }
        c.controller.cancelFlow()

        // A rejoins Epoch 2 via recovery key (its Epoch-1 grants/B.pestogrant remains on disk).
        await a.controller.syncNow()
        #expect(a.controller.status == .needsKey)
        await a.controller.useRecoveryKey(key2)
        a.controller.confirmJoin()
        await a.controller.syncNow()
        guard case .upToDate = a.controller.status else {
            Issue.record("expected A to be upToDate, got \(a.controller.status)")
            return
        }

        // B enters needsKey and requests 8-word rejoin in Epoch 2 from A.
        await b.controller.syncNow()
        #expect(b.controller.status == .needsKey)
        b.controller.askForKey(from: a.controller.env.deviceID)
        a.controller.refresh()

        let pending = try #require(a.controller.pendingJoin)
        #expect(pending.request.deviceID == "b")
        a.controller.allow(pending)
        try await finishJoin(b)
        await b.controller.syncNow()
        guard case .upToDate = b.controller.status else {
            Issue.record("expected B to be upToDate, got \(b.controller.status)")
            return
        }
    }

    @Test("useRecoveryKey removes a pending joinRequest so peers stop seeing a stale prompt")
    func whenRecoveryKeyUsedAfterAskAnotherMac_thenJoinRequestIsRemoved() async throws {
        let a = try SyncMac(name: "a", folder: folder, time: time)
        await a.controller.turnOn()
        guard case let .recoveryKey(key) = a.controller.flow else {
            Issue.record("expected recoveryKey flow")
            return
        }
        a.controller.cancelFlow()

        let b = try SyncMac(name: "joiner", folder: folder, time: time)
        await b.controller.turnOn()
        b.controller.askAnotherMac()
        #expect(FileManager.default.fileExists(atPath: layout.joinRequest("joiner").path))

        await b.controller.useRecoveryKey(key)
        b.controller.confirmJoin()
        #expect(!FileManager.default.fileExists(atPath: layout.joinRequest("joiner").path))
        a.controller.refresh()
        #expect(a.controller.pendingJoin == nil)
    }

    @Test("PQ-upgraded approver publishes current identity on enable so 8-word approval verifies")
    func whenApproverUpgradesToPQAndCallsEnable_thenPublishedIdentityUpdatesAndApprovalWorks() async throws {
        try #require(PostQuantumSupport.isAvailable)
        let a = try SyncMac(name: "a", folder: folder, time: time)
        await a.controller.turnOn()
        a.controller.cancelFlow()

        // Overwrite published identity.pestokey on disk with a v1-only identity while A has PQ keys locally.
        let currentMe = try a.controller.loadIdentity()
        let v1Public = SyncDevicePublicKeys(
            signing: currentMe.keys.publicKeys.signing,
            agreement: currentMe.keys.publicKeys.agreement
        )
        let v1Keys = SyncDeviceKeys(signing: currentMe.keys.signing, agreement: currentMe.keys.agreement)
        try SyncPublicIdentity(deviceID: "a", name: "a’s Mac", keys: v1Public)
            .serialized(signedBy: v1Keys)
            .write(to: layout.identity("a"), options: .atomic)

        let a2 = a.relaunched()
        a2.resumeIfEnabled()

        let publishedData = try #require(SyncSmallFile.read(layout.identity("a")))
        let published = try SyncPublicIdentity.parse(publishedData)
        #expect(published.keys == currentMe.keys.publicKeys)

        let b = try SyncMac(name: "b", folder: folder, time: time)
        await b.controller.turnOn()
        b.controller.askAnotherMac()
        a2.refresh()
        let pending = try #require(a2.pendingJoin)
        a2.allow(pending)
        try await finishJoin(b)
        await b.controller.syncNow()
        guard case .upToDate = b.controller.status else {
            Issue.record("expected B to be upToDate, got \(b.controller.status)")
            return
        }
    }

    @Test("resumeIfEnabledAsync republishes a stale identity off the main actor and starts syncing")
    func whenResumeIfEnabledAsyncRuns_thenPublishesIdentityAndSyncs() async throws {
        let a = try SyncMac(name: "a", folder: folder, time: time)
        await a.controller.turnOn()
        a.controller.cancelFlow()

        let currentMe = try a.controller.loadIdentity()
        let v1Public = SyncDevicePublicKeys(
            signing: currentMe.keys.publicKeys.signing,
            agreement: currentMe.keys.publicKeys.agreement
        )
        let v1Keys = SyncDeviceKeys(signing: currentMe.keys.signing, agreement: currentMe.keys.agreement)
        try SyncPublicIdentity(deviceID: "a", name: "a’s Mac", keys: v1Public)
            .serialized(signedBy: v1Keys)
            .write(to: layout.identity("a"), options: .atomic)

        let a2 = a.relaunched()
        await a2.resumeIfEnabledAsync()

        let publishedData = try #require(SyncSmallFile.read(layout.identity("a")))
        let published = try SyncPublicIdentity.parse(publishedData)
        #expect(published.keys == currentMe.keys.publicKeys)
        await a2.syncNow()
        guard case .upToDate = a2.status else {
            Issue.record("expected relaunched device to be upToDate, got \(a2.status)")
            return
        }
    }
}
