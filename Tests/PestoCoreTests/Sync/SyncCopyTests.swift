// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("Sync wording that depends on where the key lives")
struct SyncCopyTests {
    @Test("the set-up sheet promises 'nothing typed' only when the key travels in iCloud Keychain")
    func keyLine() {
        #expect(SyncCopy.keyLine(.iCloudKeychain).contains("iCloud Keychain"))
        #expect(SyncCopy.keyLine(.iCloudKeychain).contains("needs nothing typed"))
        let local = SyncCopy.keyLine(.thisDevice)
        #expect(!local.contains("needs nothing typed"))
        #expect(local.contains("recovery key"))
        #expect(local.contains("checking the words"))
    }

    @Test(
        "Reset Sync: other devices join again alone only with iCloud Keychain, otherwise they need the new key"
    )
    func resetMessage() {
        let shared = SyncCopy.resetMessage(.iCloudKeychain)
        #expect(shared.contains("join again the next time Pesto opens on them"))
        let local = SyncCopy.resetMessage(.thisDevice)
        #expect(!local.contains("join again the next time"))
        #expect(local.contains("new recovery key"))
        for mode in [SyncKeyMode.iCloudKeychain, .thisDevice] {
            #expect(SyncCopy.resetMessage(mode).contains("keeps everything it has"))
        }
    }

    @Test("one word for the idea: devices are kept matching, never alike")
    func vocabulary() {
        let all = [
            SyncCopy.intro, SyncCopy.offDetail, SyncCopy.keyLine(.iCloudKeychain), SyncCopy.keyLine(.thisDevice),
            SyncCopy.resetMessage(.iCloudKeychain), SyncCopy.resetMessage(.thisDevice), SyncCopy.keychainOffLead
        ]
        for line in all {
            #expect(!line.contains("alike"), "\(line)")
        }
        #expect(SyncCopy.intro.contains("matching"))
        #expect(!SyncCopy.keychainOffLead.contains("Nothing has been sent"))
    }

    @Test("the key sheets name iCloud Keychain only when this build could have used it")
    func keySheets() {
        #expect(SyncCopy.recoveryKeyLead(.iCloudKeychain).contains("iCloud Keychain is unavailable"))
        #expect(!SyncCopy.recoveryKeyLead(.thisDevice).contains("iCloud Keychain"))
        #expect(SyncCopy.recoveryKeyLead(.thisDevice).contains("another device"))
        #expect(SyncCopy.needsKeyLead(.iCloudKeychain).contains("iCloud Keychain"))
        #expect(!SyncCopy.needsKeyLead(.thisDevice).contains("iCloud Keychain"))
    }

    @Test("a Mac names itself and calls the others devices, because an iPhone or iPad syncs with it too")
    func whenTheDeviceIsAMac_thenTheOthersAreDevices() {
        #expect(SyncCopy.intro == "Pesto keeps your clips matching on the devices where you turn this on.")
        #expect(SyncCopy.offDetail == "Turn it on to keep your devices matching.")
        #expect(
            SyncCopy.keyLine(.thisDevice) == "The key stays on this Mac. A new device joins with the recovery key, "
                + "or you approve it here after checking the words."
        )
        #expect(
            SyncCopy.resetMessage(.thisDevice) == "Every device gets a new key. A device you removed from your Apple "
                + "Account stops receiving clips. This Mac keeps everything it has. Each other device needs the new "
                + "recovery key, or your approval, to join again."
        )
        #expect(
            SyncCopy.needsKeyLead(.thisDevice)
                == "This Mac does not have the key, so another device has to hand it over, or you enter it."
        )
        #expect(
            SyncCopy.noOtherDevice()
                == "No other device has announced itself in this folder yet. Open Pesto on the other device first."
        )
        #expect(
            SyncCopy.couldNotLeave() == "Pesto could not remove this Mac's files from the folder, so sync is still on. "
        )
        #expect(SyncCopy.keychainLocked() == "The Keychain is locked. Unlock the Mac and try again.")
        #expect(
            SyncCopy.refusal(.otherGroup) == "This folder holds a different sync from the one this Mac joined. "
                + "Nothing was changed. To use it, choose Leave Sync here first."
        )
    }

    @Test("no device calls the others Macs", arguments: SyncDeviceKind.allCases)
    func whenAnyDeviceReads_thenTheOthersAreNeverMacs(_ device: SyncDeviceKind) {
        for line in Self.everySentence(device) {
            for word in ["other Mac", "another Mac", "new Mac", "your Macs", "the Macs", "Every Mac", "A Mac "] {
                #expect(!line.contains(word), "\(line)")
            }
        }
    }

    private static func everySentence(_ device: SyncDeviceKind) -> [String] {
        let modes = [SyncKeyMode.iCloudKeychain, .thisDevice]
        let errors: [SyncError] = [
            .badSignature, .unknownSigner, .fork, .clockFarAhead, .wrongKey, .vaultWentBack, .otherGroup
        ]
        return [
            SyncCopy.intro(device), SyncCopy.offDetail(device), SyncCopy.keychainOffLead(device),
            SyncCopy.noOtherDevice(device), SyncCopy.grantDidNotOpen(device), SyncCopy.couldNotLeave(device),
            SyncCopy.keychainLocked(device), SyncCopy.corruptSyncState(device)
        ] + modes.flatMap { mode in
            [
                SyncCopy.keyLine(mode, device: device), SyncCopy.resetMessage(mode, device: device),
                SyncCopy.recoveryKeyLead(mode, device: device), SyncCopy.needsKeyLead(mode, device: device)
            ]
        } + errors.map { SyncCopy.refusal($0, device: device) }
    }

    @Test("an iPhone and an iPad name themselves and call the others devices, never Macs", arguments: [
        SyncDeviceKind.iPhone, .iPad
    ])
    func whenTheDeviceIsNotAMac_thenNoSentenceSaysMac(_ device: SyncDeviceKind) {
        for line in Self.everySentence(device) {
            #expect(!line.contains("Mac"), "\(line)")
            #expect(!line.contains("alike"), "\(line)")
        }
        #expect(SyncCopy.keyLine(.thisDevice, device: device).contains("The key stays on this \(device.name)."))
        #expect(SyncCopy.needsKeyLead(.thisDevice, device: device).hasPrefix("This \(device.name) does not have"))
        #expect(SyncCopy.resetMessage(.thisDevice, device: device).contains("This \(device.name) keeps everything"))
        #expect(SyncCopy.couldNotLeave(device).contains("this \(device.name)'s files"))
        #expect(SyncCopy.refusal(.vaultWentBack, device: device).contains("than this \(device.name) has seen"))
        #expect(SyncCopy.keyLine(.iCloudKeychain, device: device).contains("needs nothing typed"))
        #expect(!SyncCopy.keyLine(.thisDevice, device: device).contains("needs nothing typed"))
    }

    @Test("each pairing-code step that replaces the sheet in place has a sentence for VoiceOver")
    func whenAPairingStepChangesInPlace_thenVoiceOverHearsIt() {
        let name = "Studio iPhone"
        #expect(SyncCopy.pairingAnnouncement(.codeExpired, device: .iPhone) == "The pairing code expired.")
        #expect(SyncCopy.pairingAnnouncement(.codeScannedTwice, device: .mac)?.hasPrefix("Two devices scanned") == true)
        #expect(SyncCopy.pairingAnnouncement(.allowScanned(name: name, nameInUse: false), device: .iPhone)?
            .contains(name) == true)
        #expect(SyncCopy.pairingAnnouncement(.waitingForApproval(name: name), device: .iPad)?
            .contains("this iPad") == true)
        #expect(SyncCopy.pairingAnnouncement(.idle, device: .mac) == nil)
        #expect(SyncCopy.pairingRequestAnnouncement(name).contains(name))
    }
}
