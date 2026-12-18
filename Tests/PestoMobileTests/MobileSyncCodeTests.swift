// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore
@testable import PestoMobile

@Suite("Sync on an iPhone: pairing by a scanned code (ADR 0017)", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct MobileSyncCodeTests {
    let picked: URL
    let time = TimeBox()

    init() throws {
        picked = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-mobile-code-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: picked, withIntermediateDirectories: true)
    }

    private var root: URL {
        picked.appendingPathComponent(BookmarkedSyncFolder.folderName, isDirectory: true)
    }

    private func exchange(_ mac: SyncMac, _ phone: MobileSyncDevice) async {
        for _ in 0..<2 {
            time.advance()
            await mac.controller.syncNow()
            time.advance()
            await phone.sync.syncNow()
        }
    }

    private func waitForJoinOffer(_ flow: () -> SyncFlow) async throws {
        for _ in 0..<100 {
            if case .joinOffer = flow() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("expected an offer to join, got \(flow())")
    }

    private func payload(_ flow: SyncFlow) throws -> String {
        guard case let .showingCode(payload, _) = flow else { throw CocoaError(.featureUnsupported) }
        return payload
    }

    @Test("an iPhone scans the Mac's code, the Mac allows with one click and no words, and the key arrives")
    func whenTheIPhoneScansTheMacsCode_thenItJoins() async throws {
        defer { try? FileManager.default.removeItem(at: picked) }
        let mac = try SyncMac(name: "mac-a", folder: root, time: time)
        try await mac.site.copy("from the Mac")
        await mac.controller.turnOn()
        mac.controller.cancelFlow()
        time.advance()
        await mac.controller.syncNow()
        let phone = try await MobileSyncDevice(time: time)
        phone.sync.activate()
        phone.sync.useFolder(picked)
        await phone.sync.turnOn()
        #expect(phone.sync.flow == .needsKey)

        mac.controller.showPairingCode()
        #expect(try phone.sync.scanPairingCode(payload(mac.controller.flow)) == nil)
        #expect(phone.sync.flow == .waitingForApproval(name: "mac-a’s Mac"))
        mac.controller.refresh()
        let pending = try #require(mac.controller.pendingJoin)
        #expect(pending.byCode && pending.words.isEmpty)
        mac.controller.allow(pending)

        phone.sync.refresh()
        try await waitForJoinOffer { phone.sync.flow }
        phone.sync.confirmJoin()
        await exchange(mac, phone)
        #expect(try await phone.clips() == ["from the Mac"])
    }

    @Test("an iPhone in the sync scans a Mac's code, allows it with one tap, and the Mac gets the key")
    func whenTheIPhoneScansANewMacsCode_thenTheMacJoins() async throws {
        defer { try? FileManager.default.removeItem(at: picked) }
        let phone = try await MobileSyncDevice(time: time)
        try await phone.library.add("from the iPhone")
        phone.sync.activate()
        phone.sync.useFolder(picked)
        await phone.sync.turnOn()
        phone.sync.cancelFlow()
        time.advance()
        await phone.sync.syncNow()

        let mac = try SyncMac(name: "mac-a", folder: root, time: time)
        await mac.controller.turnOn()
        #expect(mac.controller.flow == .needsKey)
        mac.controller.showPairingCode()
        #expect(try phone.sync.scanPairingCode(payload(mac.controller.flow)) == nil)
        #expect(phone.sync.flow == .allowScanned(name: "mac-a’s Mac", nameInUse: false))
        phone.sync.allowScanned()
        #expect(phone.sync.flow == .idle)

        mac.controller.refresh()
        try await waitForJoinOffer { mac.controller.flow }
        mac.controller.confirmJoin()
        await exchange(mac, phone)
        #expect(try mac.clips() == ["from the iPhone"])
    }

    @Test("a scan that cannot be used is refused in place, with why, and the scanner keeps going")
    func whenTheScanCannotBeUsed_thenItIsRefusedInPlace() async throws {
        defer { try? FileManager.default.removeItem(at: picked) }
        let mac = try SyncMac(name: "mac-a", folder: root, time: time)
        await mac.controller.turnOn()
        mac.controller.cancelFlow()
        let phone = try await MobileSyncDevice(time: time)
        phone.sync.activate()
        phone.sync.useFolder(picked)
        await phone.sync.turnOn()
        #expect(phone.sync.flow == .needsKey)

        #expect(phone.sync.scanPairingCode("https://example.com") == SyncCopy.notAPairingCode(.iPhone))
        #expect(phone.sync.scanPairingCode("PESTO-PAIR:9:AAAA") == SyncCopy.codeFromNewerPesto(.iPhone))
        let foreign = SyncPairingOffer.make(
            role: .approve, vaultID: Data(repeating: 7, count: 16), deviceID: "mac-z",
            keys: SyncDeviceKeys.generate().publicKeys, now: time.now
        )
        #expect(phone.sync.scanPairingCode(foreign.payload) == SyncCopy.codeForAnotherSync(.iPhone))
        #expect(phone.sync.flow == .needsKey)
    }

    @Test("the camera's state decides what the scanner shows, and every state leaves another way in")
    func whenTheCameraStateChanges_thenTheScannerAdapts() {
        #expect(PairingScanAvailability(supported: false, available: true, access: .granted) == .unsupported)
        #expect(PairingScanAvailability(supported: true, available: true, access: .notAsked) == .needsPermission)
        #expect(PairingScanAvailability(supported: true, available: true, access: .denied) == .denied)
        #expect(PairingScanAvailability(supported: true, available: true, access: .restricted) == .restricted)
        #expect(PairingScanAvailability(supported: true, available: false, access: .granted) == .busy)
        #expect(PairingScanAvailability(supported: true, available: true, access: .granted) == .ready)
        #expect(PairingScanAvailability.denied.offersSettings)
        #expect(!PairingScanAvailability.restricted.offersSettings)
    }

    @Test("the scanner hands on a refused code again only after a pause, and nothing after one was used")
    func whenACodeIsHeldInView_thenTheGateSpacesItsRetries() {
        var clock = Date(timeIntervalSince1970: 0)
        var gate = PairingScanGate { clock }
        #expect(gate.admits("x"))
        #expect(gate.record("x", used: false) == .refusedFirst)
        #expect(!gate.admits("x"))
        #expect(gate.admits("y"))
        clock = clock.addingTimeInterval(PairingScanGate.retryAfter)
        #expect(gate.admits("x"))
        #expect(gate.record("x", used: false) == .refusedAgain)
        #expect(gate.record("y", used: true) == .used)
        clock = clock.addingTimeInterval(60)
        #expect(!gate.admits("x") && !gate.admits("z"))
    }

    @Test("the scanner shows only until a scan moves the flow on, and a one-tap decision cannot be swiped away")
    func whenTheFlowMovesOn_thenTheScannerStepEnds() {
        #expect(SyncFlowSheet.showsScanner(requested: true, flow: .idle))
        #expect(SyncFlowSheet.showsScanner(requested: true, flow: .needsKey))
        #expect(!SyncFlowSheet.showsScanner(requested: true, flow: .waitingForApproval(name: "Mac")))
        #expect(!SyncFlowSheet.showsScanner(requested: true, flow: .allowScanned(name: "Mac", nameInUse: false)))
        #expect(!SyncFlowSheet.showsScanner(requested: false, flow: .needsKey))

        #expect(SyncFlow.allowScanned(name: "Mac", nameInUse: false).isAllowingByCode(nil))
        #expect(!SyncFlow.showingCode(payload: "p", expiresAt: .now).isAllowingByCode(nil))
        #expect(!SyncFlow.needsKey.isAllowingByCode(nil))
    }

    /// A phone that made the group, with its Mac still to join.
    private func phoneWithAGroup(lock: MobileHistoryLock? = nil) async throws -> MobileSyncDevice {
        let phone = try await MobileSyncDevice(time: time, lock: lock)
        phone.sync.activate()
        phone.sync.useFolder(picked)
        await phone.sync.turnOn()
        phone.sync.cancelFlow()
        time.advance()
        await phone.sync.syncNow()
        return phone
    }

    @Test("the History Lock ends a pairing code on the iPhone at once")
    func whenTheHistoryLocks_thenTheShownCodeEnds() async throws {
        defer { try? FileManager.default.removeItem(at: picked) }
        let defaults = ThrowawayDefaults.make()
        let phone = try await phoneWithAGroup(lock: MobileHistoryLock(
            authenticator: StubUserAuthenticator(available: true, grants: true), grace: AuthenticationGrace(),
            isEnabled: { defaults.value(for: Setting.biometricLockEnabled) }
        ))
        phone.library.state.sync = phone.sync
        phone.sync.showPairingCode()
        _ = try payload(phone.sync.flow)

        defaults.set(true, for: Setting.biometricLockEnabled)
        phone.library.state.lockHistory()

        #expect(phone.sync.flow == .codeExpired)
    }

    @Test("a scanned Mac whose name is already in the sync is flagged, and Don't Allow seals nothing")
    func whenTheScannedNameIsInUse_thenDecliningGrantsNothing() async throws {
        defer { try? FileManager.default.removeItem(at: picked) }
        let phone = try await phoneWithAGroup()
        let layout = SyncFolderLayout(root: root)
        let other = SyncDeviceKeys.generate()
        try FileManager.default.createDirectory(at: layout.device("mac-x"), withIntermediateDirectories: true)
        try SyncPublicIdentity(deviceID: "mac-x", name: "mac-a’s Mac", keys: other.publicKeys)
            .serialized(signedBy: other).write(to: layout.identity("mac-x"))
        let mac = try SyncMac(name: "mac-a", folder: root, time: time)
        await mac.controller.turnOn()
        mac.controller.showPairingCode()

        #expect(try phone.sync.scanPairingCode(payload(mac.controller.flow)) == nil)
        #expect(phone.sync.flow == .allowScanned(name: "mac-a’s Mac", nameInUse: true))
        #expect(phone.sync.flow.isAllowingByCode(phone.sync.pendingJoin), "a swipe must not answer it")
        phone.sync.cancelFlow()

        let grants = (try? FileManager.default.subpathsOfDirectory(atPath: layout.devices.path)) ?? []
        #expect(!grants.contains { $0.hasSuffix(".pestogrant") })
    }

    @Test("scanning a code before the Mac's file arrives over iCloud enters waitingForPeer and advances on refresh")
    func whenMacFileArrivesAfterScan_thenWaitingForPeerAdvancesToAllow() async throws {
        defer { try? FileManager.default.removeItem(at: picked) }
        let phone = try await phoneWithAGroup()
        let mac = try SyncMac(name: "mac-a", folder: root, time: time)
        await mac.controller.turnOn()
        mac.controller.showPairingCode()
        let code = try payload(mac.controller.flow)
        let layout = SyncFolderLayout(root: root)
        let savedRequest = try #require(SyncSmallFile.read(layout.joinRequest("mac-a")))
        try FileManager.default.removeItem(at: layout.joinRequest("mac-a"))

        #expect(phone.sync.scanPairingCode(code) == nil)
        #expect(phone.sync.flow == .waitingForPeer(role: .join))

        try savedRequest.write(to: layout.joinRequest("mac-a"), options: .atomic)
        phone.sync.refresh()
        #expect(phone.sync.flow == .allowScanned(name: "mac-a’s Mac", nameInUse: false))
        phone.sync.allowScanned()
        #expect(phone.sync.flow == .idle)

        mac.controller.refresh()
        try await waitForJoinOffer { mac.controller.flow }
        mac.controller.confirmJoin()
        await exchange(mac, phone)
        #expect(mac.controller.isEnabled)
    }

    @Test("leaving foreground ends an active pairing code even while background sync still holds the folder")
    func whenForegroundDeactivatesDuringBackgroundSync_thenPairingCodeEnds() async throws {
        defer { try? FileManager.default.removeItem(at: picked) }
        let phone = try await phoneWithAGroup()
        phone.sync.activate(for: .background)
        phone.sync.showPairingCode()
        _ = try payload(phone.sync.flow)

        phone.sync.deactivate(for: .foreground)

        #expect(phone.sync.flow == .codeExpired)
    }
}
