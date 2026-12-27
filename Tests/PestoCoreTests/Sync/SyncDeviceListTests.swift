// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Devices in This Sync: only what this device verified (ADR 0017)", .serialized, .timeLimit(.minutes(1)))
@MainActor
final class SyncDeviceListTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-devices-\(UUID().uuidString)")
    let time = TimeBox()
    var layout: SyncFolderLayout {
        SyncFolderLayout(root: folder)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func settle(_ macs: SyncMac...) async {
        for _ in 0..<2 {
            for mac in macs {
                time.advance()
                await mac.controller.syncNow()
            }
        }
    }

    private func first() async throws -> SyncMac {
        let a = try SyncMac(name: "mac-a", folder: folder, time: time)
        await a.controller.turnOn()
        a.controller.cancelFlow()
        await settle(a)
        return a
    }

    private func joinByWords(_ name: String, approver a: SyncMac) async throws -> SyncMac {
        let b = try SyncMac(name: name, folder: folder, time: time)
        await b.controller.turnOn()
        b.controller.askAnotherMac()
        if case .chooseApprover = b.controller.flow { b.controller.askForKey(from: a.controller.env.deviceID) }
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        b.controller.refresh()
        b.controller.confirmJoin()
        await settle(a, b)
        return b
    }

    private func joinByCode(_ name: String, kind: SyncDeviceKind, approver a: SyncMac) async throws -> SyncMac {
        let c = try SyncMac(name: name, folder: folder, time: time, deviceKind: kind)
        await c.controller.turnOn()
        a.controller.showPairingCode()
        guard case let .showingCode(payload, _) = a.controller.flow else { throw CocoaError(.featureUnsupported) }
        c.controller.joinWithCode(payload)
        a.controller.refresh()
        try a.controller.allow(#require(a.controller.pendingJoin))
        c.controller.refresh()
        c.controller.confirmJoin()
        await settle(a, c)
        return c
    }

    private func entry(_ id: String, in mac: SyncMac) -> SyncDeviceEntry? {
        mac.controller.devices.first { $0.id == id }
    }

    @Test("this device comes first, then each verified member with its kind and last change")
    func whenTwoDevicesShareTheSync_thenEachListsBoth() async throws {
        let a = try await first()
        let b = try await joinByWords("mac-b", approver: a)
        try await b.site.copy("from b")
        await settle(a, b)
        #expect(a.controller.devices.map(\.id) == ["mac-a", "mac-b"])
        #expect(b.controller.devices.map(\.id) == ["mac-b", "mac-a"])
        #expect(a.controller.devices.first?.isThisDevice == true)
        let seenFromA = try #require(entry("mac-b", in: a))
        #expect(seenFromA.name == "mac-b’s Mac" && seenFromA.kind == .mac && !seenFromA.isThisDevice)
        #expect(try #require(seenFromA.lastChange) <= time.now)
        #expect(!seenFromA.isVanished && seenFromA.hasDetails)
    }

    @Test("who allowed a device, and how, is shown only from the allowing device's verified file")
    func whenADeviceWasAllowed_thenItsListSaysByWhomAndHow() async throws {
        let a = try await first()
        let b = try await joinByWords("mac-b", approver: a)
        let c = try await joinByCode("iphone-c", kind: .iPhone, approver: a)
        await settle(a, b, c)
        let byWords = try #require(entry("mac-b", in: c)?.addedBy)
        #expect(byWords == SyncDeviceEntry.Admission(
            approverName: "mac-a’s Mac",
            approverIsThisDevice: false,
            byCode: false
        ))
        let byCode = try #require(entry("iphone-c", in: b)?.addedBy)
        #expect(byCode.byCode && byCode.approverName == "mac-a’s Mac")
        #expect(entry("iphone-c", in: a)?.addedBy?.approverIsThisDevice == true)
        #expect(entry("iphone-c", in: b)?.kind == .iPhone)
        #expect(entry("mac-a", in: b)?.addedBy == nil, "the device that made the group was allowed by no one")
    }

    @Test("a planted identity, join request or a device of an older epoch is never listed")
    func whenTheProviderPlantsDevices_thenNoneIsListed() async throws {
        let a = try await first()
        let fake = SyncDeviceKeys.generate()
        try FileManager.default.createDirectory(at: layout.device("mac-x"), withIntermediateDirectories: true)
        try SyncPublicIdentity(deviceID: "mac-x", name: "Planted", keys: fake.publicKeys)
            .serialized(signedBy: fake).write(to: layout.identity("mac-x"))
        let y = try SyncMac(name: "mac-y", folder: folder, time: time)
        await y.controller.turnOn()
        y.controller.askAnotherMac()
        let oldEpoch = SyncDeviceRecord(
            deviceID: "mac-z", name: "Old", keys: fake.publicKeys, epoch: 0, createdAt: time.now
        )
        try FileManager.default.createDirectory(at: layout.device("mac-z"), withIntermediateDirectories: true)
        try oldEpoch.sealed(syncKey: SyncKey.generate(), vaultID: Data(count: 16), signedBy: fake)
            .write(to: layout.deviceRecord("mac-z"))
        await settle(a)
        #expect(a.controller.devices.map(\.id) == ["mac-a"])
    }

    @Test("a device whose files vanish without leaving stays listed with the last change received")
    func whenAMembersFilesVanish_thenItStaysListed() async throws {
        let a = try await first()
        let b = try await joinByWords("mac-b", approver: a)
        try await b.site.copy("from b")
        await settle(a, b)
        let before = try #require(entry("mac-b", in: a)?.lastChange)
        b.controller.suspend()
        try FileManager.default.removeItem(at: layout.device("mac-b"))
        await settle(a)
        let gone = try #require(entry("mac-b", in: a))
        #expect(gone.isVanished && gone.lastChange == before && gone.kind == .mac)
    }

    @Test("a device that used Leave Sync is no longer listed")
    func whenAMemberLeaves_thenItIsGone() async throws {
        let a = try await first()
        let b = try await joinByWords("mac-b", approver: a)
        await settle(a, b)
        b.controller.leave()
        await settle(a)
        #expect(entry("mac-b", in: a) == nil)
    }

    @Test("a device's file that is missing, or signed by other keys, leaves the pinned details and adds nothing")
    func whenADevicesFileIsMissingOrForged_thenThePinsStay() async throws {
        let a = try await first()
        let c = try await joinByCode("iphone-c", kind: .iPhone, approver: a)
        await settle(a, c)
        c.controller.suspend()
        try FileManager.default.removeItem(at: layout.about("iphone-c"))
        await settle(a)
        let missing = try #require(entry("iphone-c", in: a))
        #expect(!missing.hasDetails && missing.kind == .iPhone)

        let group = try #require(try SyncGroupManager.open(layout: layout, keyStore: a.keyStore, preferring: nil).ready)
        let forger = SyncDeviceKeys.generate()
        let forged = SyncDeviceAbout(
            deviceID: "iphone-c", kind: "iPad", epoch: group.epoch, createdAt: time.now,
            admitted: [.init(deviceID: "mac-a", byCode: true, at: time.now)]
        )
        try forged.sealed(syncKey: group.key, vaultID: group.vault.vaultID, signedBy: forger)
            .write(to: layout.about("iphone-c"))
        await settle(a)
        #expect(entry("iphone-c", in: a)?.kind == .iPhone)
        #expect(entry("mac-a", in: a)?.addedBy == nil)
    }

    @Test("rows that share a name each say when they were first seen")
    func whenTwoDevicesShareAName_thenBothAreMarked() {
        let now = Date(timeIntervalSince1970: 0)
        let rows = SyncDeviceEntry.markingSharedNames([
            SyncDeviceEntry(id: "a", name: "iPhone", kind: .iPhone, isThisDevice: true, firstSeen: now),
            SyncDeviceEntry(id: "b", name: "iPhone", kind: .iPhone, isThisDevice: false, firstSeen: now),
            SyncDeviceEntry(id: "c", name: "Mac", kind: .mac, isThisDevice: false, firstSeen: now)
        ])
        #expect(rows.map(\.sharesName) == [true, true, false])
    }

    @Test("a row says what is known and nothing that sounds like presence")
    func whenARowIsWorded_thenItSaysOnlyWhatIsKnown() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let en = Locale(identifier: "en_US")
        let me = SyncDeviceEntry(id: "a", name: "Mac", kind: .mac, isThisDevice: true, firstSeen: now)
        #expect(me.detail(thisDevice: .mac, now: now, locale: en) == "This Mac")
        let quiet = SyncDeviceEntry(id: "b", name: "iPad", kind: .iPad, isThisDevice: false, firstSeen: now)
        #expect(quiet.detail(thisDevice: .mac, now: now, locale: en) == "iPad · No changes received yet")
        var recent = quiet
        recent.lastChange = now.addingTimeInterval(-300)
        #expect(recent.detail(thisDevice: .mac, now: now, locale: en) == "iPad · Last change received 5 minutes ago")
        var gone = quiet
        gone.isVanished = true
        gone.lastChange = now
        #expect(gone.detail(thisDevice: .mac, now: now, locale: en).hasPrefix("iPad · No changes received since "))
        var unknown = quiet
        unknown.hasDetails = false
        unknown.addedBy = .init(approverName: "Mac", approverIsThisDevice: true, byCode: true)
        #expect(unknown.detail(thisDevice: .mac, now: now, locale: en)
            == "iPad · details unavailable · No changes received yet · Added by this Mac")
        #expect(me.symbolName == "laptopcomputer" && quiet.symbolName == "ipad")
        var unknownKind = quiet
        unknownKind.kind = nil
        #expect(unknownKind.symbolName == "questionmark.circle")
        for row in [me, quiet, gone, unknown] {
            let text = row.detail(thisDevice: .mac, now: now, locale: en).lowercased()
            #expect(!["online", "connected", "last seen", "active"].contains { text.contains($0) })
        }
    }

    @Test("after Reset Sync a device that rejoins starts a fresh list, even in a new run")
    func whenSyncIsReset_thenARejoiningDeviceForgetsTheOldList() async throws {
        let a = try await first()
        let b = try await joinByWords("mac-b", approver: a)
        let c = try await joinByWords("mac-c", approver: a)
        await settle(a, b, c)
        #expect(b.controller.devices.map(\.id).contains("mac-c"))
        c.controller.suspend()
        await a.controller.reset()
        guard case let .recoveryKey(key) = a.controller.flow else {
            Issue.record("expected the new recovery key, got \(a.controller.flow)")
            return
        }
        await settle(b)
        #expect(b.controller.devices.isEmpty, "a device that needs the new key lists nothing")
        let relaunched = b.relaunched()
        await relaunched.useRecoveryKey(key)
        relaunched.confirmJoin()
        for _ in 0..<2 {
            time.advance()
            await a.controller.syncNow()
            await relaunched.syncNow()
        }
        #expect(relaunched.devices.map(\.id).sorted() == ["mac-a", "mac-b"])
    }

    @Test("a left marker without the leaving device's signature never removes a row")
    func whenALeftMarkerIsPlanted_thenTheDeviceStaysListed() async throws {
        let a = try await first()
        let b = try await joinByWords("mac-b", approver: a)
        try await b.site.copy("from b")
        await settle(a, b)
        b.controller.suspend()
        try FileManager.default.removeItem(at: layout.device("mac-b"))
        try FileManager.default.createDirectory(
            at: layout.leftMarker("mac-b").deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data().write(to: layout.leftMarker("mac-b"))
        await settle(a)
        #expect(entry("mac-b", in: a)?.isVanished == true)
        try Data(count: 64).write(to: layout.leftMarker("mac-b"))
        await settle(a)
        #expect(entry("mac-b", in: a)?.isVanished == true)
    }

    @Test("a device that left stays off the list when its old files are put back")
    func whenADepartedDevicesFilesReturn_thenItIsNotListedAgain() async throws {
        let a = try await first()
        let b = try await joinByWords("mac-b", approver: a)
        await settle(a, b)
        let kept = folder.appendingPathExtension("kept")
        defer { try? FileManager.default.removeItem(at: kept) }
        try FileManager.default.copyItem(at: layout.device("mac-b"), to: kept)
        b.controller.leave()
        await settle(a)
        #expect(entry("mac-b", in: a) == nil)
        try FileManager.default.copyItem(at: kept, to: layout.device("mac-b"))
        try FileManager.default.removeItem(at: layout.leftMarker("mac-b"))
        await settle(a)
        #expect(entry("mac-b", in: a) == nil)
    }

    @Test("a details file from a newer Pesto, with a field this one does not know, still opens")
    func whenTheDetailsGainAField_thenAnOlderReaderStillOpensThem() throws {
        let keys = SyncDeviceKeys.generate()
        let key = SyncKey.generate()
        let vault = Data(count: 16)
        let record = SyncDeviceRecord(
            deviceID: "mac-b",
            name: "B",
            keys: keys.publicKeys,
            epoch: 1,
            createdAt: time.now
        )
        let payload = Data(
            #"{"admitted":[],"createdAt":0,"deviceID":"mac-b","epoch":1,"kind":"mac","later":true}"#.utf8
        )
        let header = SyncDeviceAbout(deviceID: "mac-b", kind: "", epoch: 1, createdAt: time.now, admitted: [])
        let sealed = try header.sealed(payload: payload, syncKey: key, vaultID: vault, signedBy: keys)
        let opened = try SyncDeviceAbout.open(sealed, syncKey: key, vaultID: vault, epoch: 1, signer: record)
        #expect(opened.kind == "mac")
        let forged = try header.sealed(
            payload: payload, syncKey: key, vaultID: vault, signedBy: SyncDeviceKeys.generate()
        )
        #expect(throws: (any Error).self) {
            try SyncDeviceAbout.open(forged, syncKey: key, vaultID: vault, epoch: 1, signer: record)
        }
    }

    @Test("the list empties when this device is paused, locked or its folder is gone")
    func whenSyncCannotLook_thenNothingIsListed() async throws {
        let a = try await first()
        #expect(a.controller.devices.map(\.id) == ["mac-a"])
        a.lock.isOn = true
        await settle(a)
        #expect(a.controller.devices.isEmpty)
        a.lock.isOn = false
        await settle(a)
        #expect(a.controller.devices.map(\.id) == ["mac-a"])
        try FileManager.default.removeItem(at: folder)
        await settle(a)
        #expect(a.controller.devices.isEmpty)
        a.controller.pause()
        #expect(a.controller.devices.isEmpty)
    }

    @Test("an unchanged details file is not written again by a new run")
    func whenTheAppRelaunches_thenTheDetailsFileStays() async throws {
        let a = try await first()
        let before = try Data(contentsOf: layout.about("mac-a"))
        let relaunched = a.relaunched()
        relaunched.resumeIfEnabled()
        time.advance()
        await relaunched.syncNow()
        #expect(try Data(contentsOf: layout.about("mac-a")) == before)
        #expect(relaunched.devices.map(\.id) == ["mac-a"])
    }

    @Test("a mark from before changes were dated never reads as nothing received")
    func whenAnOldMarkHasNoDate_thenTheRowDoesNotSayNothingArrived() {
        let now = Date(timeIntervalSince1970: 0)
        var row = SyncDeviceEntry(
            id: "b", name: "iPad", kind: .iPad, isThisDevice: false, firstSeen: now, hasReceived: true
        )
        #expect(row.detail(thisDevice: .mac, now: now) == "iPad")
        row.isVanished = true
        #expect(row.detail(thisDevice: .mac, now: now) == "iPad · No longer in the sync folder")
    }

    @Test("taking a device's mark from a read-ahead copy keeps what was noted meanwhile")
    func whenAnAdmissionArrivesDuringARead_thenItSurvivesTheMark() {
        var water = SyncHighWater()
        let readAhead = water
        water.noteAdmission(.init(deviceID: "mac-b", byCode: true, at: .now))
        water.adoptMark(of: "mac-c", from: readAhead)
        #expect(water.admitted?.map(\.deviceID) == ["mac-b"])
    }

    @Test("a planted unsigned left marker never forgets a device's high-water mark or enables rollback")
    func whenAnUnsignedLeftMarkerIsPlanted_thenHighWaterMarkStaysProtected() async throws {
        let a = try await first()
        let b = try await joinByWords("mac-b", approver: a)
        try await b.site.copy("from b")
        await settle(a, b)
        let savedMark = try #require(a.highWater.mark(for: "mac-b"))

        b.controller.suspend()
        try FileManager.default.removeItem(at: layout.device("mac-b"))
        try FileManager.default.createDirectory(
            at: layout.leftMarker("mac-b").deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data().write(to: layout.leftMarker("mac-b"))
        await settle(a)
        #expect(a.highWater.mark(for: "mac-b") == savedMark)

        try Data(count: 64).write(to: layout.leftMarker("mac-b"))
        await settle(a)
        #expect(a.highWater.mark(for: "mac-b") == savedMark)
    }

    @Test("a signed left marker arriving before the device folder disappears still adopts clips once the folder goes")
    func whenSignedLeftMarkerArrivesBeforeFolderRemoval_thenAdoptionStillSucceeds() async throws {
        let a = try await first()
        let b = try await joinByWords("mac-b", approver: a)
        try await b.site.copy("from b")
        await settle(a, b)
        #expect(a.highWater.mark(for: "mac-b") != nil)

        // Simulate iCloud Drive delivering left/<id> before removing devices/<id>.
        let backup = folder.appendingPathExtension("b-folder")
        defer { try? FileManager.default.removeItem(at: backup) }
        try FileManager.default.copyItem(at: layout.device("mac-b"), to: backup)
        b.controller.leave()
        try FileManager.default.copyItem(at: backup, to: layout.device("mac-b"))

        // Pass 1: devices/mac-b still present, left/mac-b signed -> noteDepartures records departed and clears pin.
        await settle(a)
        #expect(a.highWater.departed?.contains("mac-b") == true)
        #expect(a.highWater.mark(for: "mac-b") != nil)

        // Pass 2: devices/mac-b now disappears -> adoption must still verify via water.departed and forget mark.
        try FileManager.default.removeItem(at: layout.device("mac-b"))
        await settle(a)
        #expect(a.highWater.mark(for: "mac-b") == nil)
    }

    @Test("cold start after another device ran Reset Sync deletes old grants and clears stale epoch marks")
    func whenColdStartingAfterResetSync_thenOldGrantsAndEpochMarksAreCleared() async throws {
        let a = try await first()
        let b = try await joinByWords("mac-b", approver: a)
        try await a.site.copy("epoch 1 clip")
        await settle(a, b)
        #expect(b.highWater.mark(for: "mac-a")?.epoch == 1)

        // Plant an epoch-1 grant directory for mac-b to verify cold-start cleanup.
        let oldGrantDir = layout.grants("mac-b")
        try FileManager.default.createDirectory(at: oldGrantDir, withIntermediateDirectories: true)
        try Data("stale-grant".utf8).write(to: oldGrantDir.appendingPathComponent("old.pestogrant"))

        // Simulate shared iCloud Keychain delivering the new epoch key to B while B is quit.
        b.controller.suspend()
        await a.controller.reset()
        guard case .recoveryKey = a.controller.flow else {
            Issue.record("expected recovery key after reset")
            return
        }
        let vault2 = try #require(
            try SyncGroupManager.open(layout: layout, keyStore: a.keyStore, preferring: nil).ready
        )
        try b.keyStore.saveSyncKey(vault2.key, vaultID: vault2.vault.vaultID, epoch: vault2.epoch)

        let relaunched = b.relaunched()
        relaunched.resumeIfEnabled()
        time.advance()
        await relaunched.syncNow()

        #expect(!FileManager.default.fileExists(atPath: oldGrantDir.path))
        #expect(b.highWater.marks.values.allSatisfy { $0.epoch == vault2.epoch })
    }

    @Test("openGroup prefers the joined vault ID when a lower vault ID is planted alongside it")
    func whenLowerVaultIDIsPlanted_thenOpenGroupPrefersJoinedVault() throws {
        let key1 = SyncKey.generate()
        let key2 = SyncKey.generate()
        let dev1 = SyncDeviceKeys.generate()
        let dev2 = SyncDeviceKeys.generate()
        let joinedID = Data(repeating: 0xAA, count: 16)
        let plantedID = Data(repeating: 0x01, count: 16)
        let keyStore = ThisDeviceSyncKeyStore(secrets: MemorySecrets())
        try keyStore.saveSyncKey(key1, vaultID: joinedID, epoch: 1)
        try keyStore.saveSyncKey(key2, vaultID: plantedID, epoch: 1)

        let vaultJoined = SyncVault.create(vaultID: joinedID, epoch: 1, syncKey: key1, creator: dev1)
        let vaultPlanted = SyncVault.create(vaultID: plantedID, epoch: 1, syncKey: key2, creator: dev2)
        try FileManager.default.createDirectory(at: layout.root, withIntermediateDirectories: true)
        try vaultJoined.serialized(signedBy: dev1).write(to: layout.vault(epoch: 1))
        try vaultPlanted.serialized(signedBy: dev2)
            .write(to: layout.root.appendingPathComponent("vault-0001-planted.pestovault"))

        let opened = try SyncGroupManager.openGroup(layout: layout, keyStore: keyStore, preferring: joinedID)
        #expect(opened?.vault.vaultID == joinedID)
    }
}

private extension SyncMac {
    var highWater: SyncHighWater {
        environment.highWater.load()
    }
}

private extension SyncGroupOpening {
    var ready: SyncGroup? {
        if case let .ready(group) = self { return group }
        return nil
    }
}
