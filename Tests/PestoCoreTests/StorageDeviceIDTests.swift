// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Synchronization
import Testing
@testable import PestoCore

@Suite("Capture and the device ID")
struct StorageDeviceIDTests {
    private func capture(_ text: String) -> PasteboardCapture {
        PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: Data(text.utf8), payloadString: text, timestamp: .now,
            contentHash: SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        )
    }

    @Test("a copy is kept while the device ID cannot be read, and the next one carries the real ID")
    func whenTheDeviceIDIsUnavailable_thenTheCopyIsKept() async throws {
        let ids = Mutex([DeviceIdentity.unavailableID, "this-mac"])
        let container = try ModelContainerSetup.makeInMemory()
        let storage = StorageService(modelContainer: container, environment: .testing {
            $0.deviceID = { ids.withLock { $0.count > 1 ? $0.removeFirst() : $0[0] } }
        })

        for text in ["basil", "pine nuts", "garlic"] {
            try await storage.ingest(capture(text))
        }

        let kept = try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>()).map(\.deviceID).sorted()
        #expect(kept == ["this-mac", "this-mac", DeviceIdentity.unavailableID])
    }
}
