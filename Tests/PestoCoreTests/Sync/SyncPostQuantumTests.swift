// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import Testing
@testable import PestoCore

@Suite("Post-quantum sync: X-Wing grants, hybrid Ed25519 + ML-DSA-65 signatures, and downgrade refusal")
struct SyncPostQuantumTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func pqKeys() throws -> SyncDeviceKeys {
        try #require(PostQuantumSupport.isAvailable ? SyncDeviceKeys.generate(includePostQuantum: true) : nil)
    }

    private func classicalKeys() -> SyncDeviceKeys {
        SyncDeviceKeys.generate(includePostQuantum: false)
    }

    @Test("X-Wing grant v2 seals and opens across 8-word and QR pairing, while v1-only reader refuses v2")
    func whenGrantSealedWithXWing_thenOpensOnPQAndRefusedByV1Reader() throws {
        let approver = try pqKeys()
        let joiner = try pqKeys()
        let syncKey = SyncKey.generate()
        let vaultID = Data(repeating: 0xAB, count: 16)

        let request = try SyncJoinRequest(
            deviceID: "joiner-1", name: "iPhone", keys: joiner.publicKeys, vaultID: vaultID,
            approverKeyID: approver.publicKeys.keyID, createdAt: now
        ).signed(by: joiner)

        let grant = try SyncGrant.seal(
            key: syncKey, vaultID: vaultID, epoch: 1, to: request, approver: approver
        )
        #expect(grant.version == 2)
        #expect(grant.encapsulatedKey.count == PostQuantumSupport.xWingEncapsulatedKeyBytes)
        #expect(grant.pqSignature != nil)

        let parsed = try SyncGrant.parse(grant.serialized())
        let opened = try parsed.open(
            device: joiner, deviceID: "joiner-1", vaultID: vaultID, expectedApprover: approver.publicKeys
        )
        #expect(opened.key == syncKey)
        #expect(opened.epoch == 1)

        // A v1-only reader (without X-Wing private key) refuses v2 with unsupportedVersion.
        let v1Joiner = SyncDeviceKeys(signing: joiner.signing, agreement: joiner.agreement)
        #expect(throws: SyncError.unsupportedVersion) {
            _ = try parsed.open(
                device: v1Joiner, deviceID: "joiner-1", vaultID: vaultID, expectedApprover: approver.publicKeys
            )
        }
    }

    @Test("Grant downgrade to v1 is refused when both devices published X-Wing keys")
    func whenClassicalV1GrantOfferedBetweenPQDevices_thenDowngradeRefused() throws {
        let approver = try pqKeys()
        let joiner = try pqKeys()
        let syncKey = SyncKey.generate()
        let vaultID = Data(repeating: 0xCD, count: 16)

        let v1Approver = SyncDeviceKeys(signing: approver.signing, agreement: approver.agreement)
        let v1JoinerPub = SyncDevicePublicKeys(
            signing: joiner.publicKeys.signing,
            agreement: joiner.publicKeys.agreement
        )
        let v1Request = try SyncJoinRequest(
            deviceID: "joiner-1", name: "iPhone", keys: v1JoinerPub, vaultID: vaultID,
            approverKeyID: v1Approver.publicKeys.keyID, createdAt: now
        ).signed(by: joiner)

        // Force a v1 grant from a classical-only approver view, then re-sign with PQ approver pretending v1.
        var downgraded = try SyncGrant.seal(
            key: syncKey, vaultID: vaultID, epoch: 1, to: v1Request, approver: v1Approver
        )
        #expect(downgraded.version == nil)
        downgraded.approver = approver.publicKeys
        downgraded = try downgraded.resignedForTesting(by: approver)

        #expect(throws: SyncError.downgradeRefused) {
            _ = try downgraded.open(
                device: joiner, deviceID: "joiner-1", vaultID: vaultID, expectedApprover: approver.publicKeys
            )
        }
    }

    @Test("Mixed-OS pairing falls back to v1 when one device is on macOS 15 / iOS 18")
    func whenOneDeviceIsClassicalOnly_thenMixedPairingUsesV1AndOpens() throws {
        let pqApprover = try pqKeys()
        let legacyJoiner = classicalKeys()
        let syncKey = SyncKey.generate()
        let vaultID = Data(repeating: 0xEF, count: 16)

        let request = try SyncJoinRequest(
            deviceID: "mac15", name: "Old Mac", keys: legacyJoiner.publicKeys, vaultID: vaultID,
            approverKeyID: pqApprover.publicKeys.keyID, createdAt: now
        ).signed(by: legacyJoiner)

        let grant = try SyncGrant.seal(
            key: syncKey, vaultID: vaultID, epoch: 1, to: request, approver: pqApprover
        )
        #expect(grant.version == nil)
        #expect(grant.pqSignature != nil)

        let parsed = try SyncGrant.parse(grant.serialized())
        let opened = try parsed.open(
            device: legacyJoiner, deviceID: "mac15", vaultID: vaultID, expectedApprover: pqApprover.publicKeys
        )
        #expect(opened.key == syncKey)
    }

    @Test("Pairing words and QR fingerprint commit to PQ keys when present and preserve v1 bytes when absent")
    func whenPQKeysStrippedOrSwapped_thenPairingWordsAndQRTagFail() throws {
        let approver = try pqKeys()
        let joiner = try pqKeys()
        let vaultID = Data(repeating: 0x11, count: 16)

        let reqFull = SyncJoinRequest(
            deviceID: "j1", name: "J", keys: joiner.publicKeys, vaultID: vaultID,
            approverKeyID: approver.publicKeys.keyID, createdAt: now
        )
        let strippedApprover = SyncDevicePublicKeys(
            signing: approver.publicKeys.signing,
            agreement: approver.publicKeys.agreement
        )
        #expect(reqFull.pairingWords(approver: approver.publicKeys) != reqFull.pairingWords(approver: strippedApprover))
        #expect(SyncPairingTag.fingerprint(of: approver.publicKeys) != SyncPairingTag.fingerprint(of: strippedApprover))

        let offer = SyncPairingOffer.make(
            role: .approve, vaultID: vaultID, deviceID: "a1", keys: approver.publicKeys, now: now
        )
        var taggedReq = reqFull
        taggedReq.pairingTag = SyncPairingTag.forRequest(taggedReq, approver: approver.publicKeys, offer: offer)
        #expect(SyncPairingTag.verifies(taggedReq, approver: approver.publicKeys, offer: offer))
        #expect(!SyncPairingTag.verifies(taggedReq, approver: strippedApprover, offer: offer))
    }

    @Test("JSON sync artifacts verify hybrid signatures and refuse missing ML-DSA-65 signature")
    func whenJSONSyncArtifactStripsPQSignature_thenDowngradeRefused() throws {
        let signer = try pqKeys()
        let syncKey = SyncKey.generate()
        let vaultID = Data(repeating: 0x22, count: 16)
        let trust = SyncTrust([signer.publicKeys], devices: ["dev1": signer.publicKeys.keyID])

        // 1. SyncJoinRequest & 2. SyncPublicIdentity
        var joinReq = try SyncJoinRequest(
            deviceID: "dev1", name: "Mac", keys: signer.publicKeys, vaultID: vaultID,
            approverKeyID: "", createdAt: now
        ).signed(by: signer)
        #expect(joinReq.pqSignature != nil)
        joinReq.pqSignature = nil
        #expect(throws: SyncError.downgradeRefused) { _ = try SyncJoinRequest.parse(joinReq.serialized()) }

        let idData = try SyncPublicIdentity(deviceID: "dev1", name: "Mac", keys: signer.publicKeys)
            .serialized(signedBy: signer)
        var idJSON = try JSONDecoder().decode(SyncPublicIdentity.self, from: idData)
        #expect(idJSON.pqSignature != nil)
        idJSON.pqSignature = nil
        #expect(throws: SyncError.downgradeRefused) {
            _ = try SyncPublicIdentity.parse(SyncManifest.canonical(idJSON))
        }

        // 3. SyncManifest
        var manifest = try SyncManifest(
            vaultID: vaultID.hexString, deviceID: "dev1", epoch: 1, firstSequence: 1, lastSequence: 1, recordCount: 1,
            bodyDigest: SyncManifest.zeroHash, previousManifestHash: SyncManifest.zeroHash,
            createdAt: now, signerKeyID: signer.publicKeys.keyID, snapshot: nil
        ).signed(by: signer)
        try manifest.verify(trust: trust)
        manifest.pqSignature = nil
        #expect(throws: SyncError.downgradeRefused) { try manifest.verify(trust: trust) }

        // 4. SyncGrant signature downgrade
        var grant = try SyncGrant.seal(key: syncKey, vaultID: vaultID, epoch: 1, to: joinReq, approver: signer)
        grant.pqSignature = nil
        #expect(!grant.verifySignature(against: trust, deviceID: "dev1"))
        #expect(throws: SyncError.downgradeRefused) {
            _ = try grant.open(device: signer, deviceID: "dev1", vaultID: vaultID, expectedApprover: signer.publicKeys)
        }
    }

    @Test("SyncHead and SyncAppCatalog verify hybrid signatures and refuse downgrade")
    func whenHeadOrCatalogStripsPQSignature_thenDowngradeRefused() throws {
        let signer = try pqKeys()
        let v1Signer = SyncDeviceKeys(signing: signer.signing, agreement: signer.agreement)
        let syncKey = SyncKey.generate()
        let trust = SyncTrust([signer.publicKeys], devices: ["dev1": signer.publicKeys.keyID])

        // 5. SyncHead & 6. SyncAppCatalog (round-trip + v1 signature downgrade)
        let head = SyncHead(
            deviceID: "dev1", epoch: 1, lastSequence: 1, lastManifestHash: SyncManifest.zeroHash,
            cursors: [:], writtenAt: now, signerKeyID: signer.publicKeys.keyID
        )
        #expect(try SyncHead.open(
            head.sealed(syncKey: syncKey, signedBy: signer),
            syncKey: syncKey,
            trust: trust,
            deviceID: "dev1",
            epoch: 1
        ).pqSignature != nil)
        #expect(throws: SyncError.downgradeRefused) {
            _ = try SyncHead.open(
                head.sealed(syncKey: syncKey, signedBy: v1Signer),
                syncKey: syncKey,
                trust: trust,
                deviceID: "dev1",
                epoch: 1
            )
        }

        let catalog = SyncAppCatalog(deviceID: "dev1", epoch: 1, entries: [], signerKeyID: signer.publicKeys.keyID)
        #expect(try SyncAppCatalog.open(
            catalog.sealed(syncKey: syncKey, signedBy: signer),
            syncKey: syncKey,
            trust: trust,
            deviceID: "dev1",
            epoch: 1
        ).pqSignature != nil)
        #expect(throws: SyncError.downgradeRefused) {
            _ = try SyncAppCatalog.open(
                catalog.sealed(syncKey: syncKey, signedBy: v1Signer),
                syncKey: syncKey,
                trust: trust,
                deviceID: "dev1",
                epoch: 1
            )
        }
    }

    @Test("Binary sync artifacts and SyncDeviceRecord verify hybrid signatures and refuse downgrade")
    func whenBinarySyncArtifactStripsPQSignature_thenDowngradeRefused() throws {
        let signer = try pqKeys()
        let v1Signer = SyncDeviceKeys(signing: signer.signing, agreement: signer.agreement)
        let syncKey = SyncKey.generate()
        let vaultID = Data(repeating: 0x33, count: 16)

        // 7. SyncDeviceRecord
        let rec = SyncDeviceRecord(deviceID: "dev1", name: "Mac", keys: signer.publicKeys, epoch: 1, createdAt: now)
        let openedRec = try SyncDeviceRecord.open(
            rec.sealed(syncKey: syncKey, vaultID: vaultID, signedBy: signer),
            syncKey: syncKey, vaultID: vaultID, epoch: 1, deviceID: "dev1"
        )
        #expect(openedRec.pqSignature != nil)
        #expect(throws: SyncError.downgradeRefused) {
            _ = try SyncDeviceRecord.open(
                rec.sealed(syncKey: syncKey, vaultID: vaultID, signedBy: v1Signer),
                syncKey: syncKey, vaultID: vaultID, epoch: 1, deviceID: "dev1"
            )
        }

        // 8. SyncVault v2
        let vault = SyncVault.create(vaultID: vaultID, epoch: 1, syncKey: syncKey, creator: signer)
        let parsedVault = try SyncVault.parse(vault.serialized(signedBy: signer))
        #expect(parsedVault.creator.pqSigning == signer.publicKeys.pqSigning)
        #expect(parsedVault.accepts(syncKey))

        // 9. SyncDeviceAbout v2
        let about = SyncDeviceAbout(deviceID: "dev1", kind: "mac", epoch: 1, createdAt: now, admitted: [])
        let aboutData = try about.sealed(syncKey: syncKey, vaultID: vaultID, signedBy: signer)
        #expect(aboutData.prefix(8) == Data("PSTOINF2".utf8))
        #expect(try SyncDeviceAbout.open(aboutData, syncKey: syncKey, vaultID: vaultID, epoch: 1, signer: openedRec)
            .deviceID == "dev1")
        #expect(throws: SyncError.downgradeRefused) {
            _ = try SyncDeviceAbout.open(
                about.sealed(syncKey: syncKey, vaultID: vaultID, signedBy: v1Signer),
                syncKey: syncKey,
                vaultID: vaultID,
                epoch: 1,
                signer: openedRec
            )
        }

        // 10. SyncDeparture v2 & KeychainDeviceKeyStore companion persistence
        let left = try SyncDeparture.signed(vaultID: vaultID, epoch: 1, deviceID: "dev1", by: signer)
        #expect(left.prefix(8) == Data("PSTOLFT2".utf8))
        #expect(SyncDeparture.verifies(left, vaultID: vaultID, epoch: 1, deviceID: "dev1", keys: signer.publicKeys))
        let downgradedLeft = try SyncDeparture.signed(vaultID: vaultID, epoch: 1, deviceID: "dev1", by: v1Signer)
        #expect(!SyncDeparture.verifies(
            downgradedLeft,
            vaultID: vaultID,
            epoch: 1,
            deviceID: "dev1",
            keys: signer.publicKeys
        ))

        let deviceStore = KeychainDeviceKeyStore(secrets: MemorySecrets())
        try deviceStore.saveDeviceKeys(signer)
        let loaded = try #require(try deviceStore.deviceKeys())
        #expect(loaded.publicKeys == signer.publicKeys)
    }

    @Test("Monotone PQ ratchet in SyncHighWater rejects a replacement pin that drops PQ keys")
    func whenPinAlreadyHasPQKeys_thenDowngradedKeysAreRejected() throws {
        let signer = try pqKeys()
        var water = SyncHighWater()
        let first = SyncHighWater.Pin(
            name: "Mac", kind: "mac", firstSeen: now, addedBy: nil, addedByCode: nil, keys: signer.publicKeys
        )
        water.pin("dev1", first)
        let stripped = SyncDevicePublicKeys(
            signing: signer.publicKeys.signing, agreement: signer.publicKeys.agreement
        )
        let downgraded = SyncHighWater.Pin(
            name: "Mac", kind: "mac", firstSeen: now, addedBy: nil, addedByCode: nil, keys: stripped
        )
        water.pin("dev1", downgraded)
        #expect(water.pins?["dev1"]?.keys == signer.publicKeys)
    }

    @Test("Reset Sync removes this device's old grants so stale X25519 grants do not linger")
    func whenResetSyncRuns_thenOldGrantsAreRemoved() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-pq-reset-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let layout = SyncFolderLayout(root: root)
        let keys = try pqKeys()
        let identity = SyncIdentity(deviceID: "mac1", name: "Mac", keys: keys)
        let keyStore = ThisDeviceSyncKeyStore(secrets: MemorySecrets())

        let (group, _) = try SyncGroupManager.create(layout: layout, identity: identity, keyStore: keyStore, now: now)
        try FileManager.default.createDirectory(at: layout.grants("mac1"), withIntermediateDirectories: true)
        let staleGrant = layout.grants("mac1").appendingPathComponent("other.pestogrant")
        try Data("stale".utf8).write(to: staleGrant)
        #expect(FileManager.default.fileExists(atPath: staleGrant.path))

        _ = try SyncGroupManager.reset(
            layout: layout, from: group, identity: identity, keyStore: keyStore, now: now
        )
        #expect(!FileManager.default.fileExists(atPath: staleGrant.path))
    }

    @Test("SyncGrant v2 pairingTag, half-PQ keys, SyncVault v2 tampering, and pinned SyncGroup.trust")
    func whenGrantTagOrVaultTamperedOrRecordRolledBack_thenRejected() throws {
        let approver = try pqKeys()
        let joiner = try pqKeys()
        let syncKey = SyncKey.generate()
        let vaultID = Data(repeating: 0x44, count: 16)
        let offer = SyncPairingOffer.make(
            role: .join, vaultID: vaultID, deviceID: "joiner-1", keys: joiner.publicKeys, now: now
        )
        let request = try SyncJoinRequest(
            deviceID: "joiner-1", name: "iPhone", keys: joiner.publicKeys, vaultID: vaultID,
            approverKeyID: approver.publicKeys.keyID, createdAt: now
        ).signed(by: joiner)
        var grant = try SyncGrant.seal(
            key: syncKey, vaultID: vaultID, epoch: 1, to: request, approver: approver, pairing: offer
        )
        #expect(SyncPairingTag.verifies(grant, joiner: joiner.publicKeys, offer: offer))
        grant.encapsulatedKey[0] ^= 0xFF
        #expect(!SyncPairingTag.verifies(grant, joiner: joiner.publicKeys, offer: offer))

        let halfPQ = SyncDevicePublicKeys(
            signing: joiner.publicKeys.signing,
            agreement: joiner.publicKeys.agreement,
            pqSigning: joiner.publicKeys.pqSigning,
            pqAgreement: nil
        )
        let badReq = SyncJoinRequest(
            deviceID: "bad-1", name: "Bad", keys: halfPQ, vaultID: vaultID, createdAt: now
        )
        #expect(throws: SyncError.malformed("pq keys")) {
            _ = try SyncJoinRequest.parse(badReq.signed(by: joiner).serialized())
        }

        let vault = SyncVault.create(vaultID: vaultID, epoch: 1, syncKey: syncKey, creator: approver)
        var vaultData = try vault.serialized(signedBy: approver)
        vaultData[vaultData.count - 10] ^= 0xFF
        #expect(throws: SyncError.badSignature) {
            _ = try SyncVault.parse(vaultData)
        }

        let downgradedRec = SyncDeviceRecord(
            deviceID: "dev1",
            name: "Mac",
            keys: SyncDevicePublicKeys(signing: approver.publicKeys.signing, agreement: approver.publicKeys.agreement),
            epoch: 1,
            createdAt: now
        )
        let group = SyncGroup(vault: vault, key: syncKey, devices: [downgradedRec])
        let trust = group.trust(pinnedKeys: ["dev1": approver.publicKeys])
        #expect(trust.signers[approver.publicKeys.keyID] == approver.publicKeys)
    }

    @Test("Per-epoch key pin rejects classical key swaps on classical or PQ peers while allowing honest OS PQ upgrade")
    func whenClassicalKeysSwappedOnPinnedPeer_thenPinRejectsSwapAndAllowsHonestPQUpgrade() throws {
        let original = try pqKeys()
        let originalClassicalOnly = SyncDevicePublicKeys(
            signing: original.publicKeys.signing,
            agreement: original.publicKeys.agreement
        )
        let attacker = try pqKeys()

        // Honest upgrade from classical-only to PQ preserving classical keys is accepted.
        #expect(original.publicKeys.enforcingPostQuantumPin(from: originalClassicalOnly) == original.publicKeys)

        // Swapping classical keys on a classical-only peer is rejected.
        #expect(attacker.publicKeys.enforcingPostQuantumPin(from: originalClassicalOnly) == originalClassicalOnly)
        let attackerClassicalOnly = SyncDevicePublicKeys(
            signing: attacker.publicKeys.signing,
            agreement: attacker.publicKeys.agreement
        )
        #expect(attackerClassicalOnly.enforcingPostQuantumPin(from: originalClassicalOnly) == originalClassicalOnly)

        // Swapping classical keys while keeping PQ keys is rejected.
        let mixedClassicalSwap = SyncDevicePublicKeys(
            signing: attacker.publicKeys.signing,
            agreement: original.publicKeys.agreement,
            pqSigning: original.publicKeys.pqSigning,
            pqAgreement: original.publicKeys.pqAgreement
        )
        #expect(mixedClassicalSwap.enforcingPostQuantumPin(from: original.publicKeys) == original.publicKeys)
    }
}
