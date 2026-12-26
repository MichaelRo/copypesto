// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import PestoCore
import SwiftData
import Testing
@testable import Pesto

extension HostedGlobals {
    @Suite("The key canary opens a few small clips")
    struct KeyCanaryTests {
        private func store(_ texts: [String]) async throws -> ModelContainer {
            let container = try ModelContainerSetup.makeInMemory()
            let service = StorageService(modelContainer: container)
            for text in texts {
                let payload = Data(text.utf8)
                try await service.ingest(PasteboardCapture(
                    typeIdentifier: "public.utf8-plain-text", payload: payload, payloadString: text,
                    contentHash: SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
                ))
            }
            return container
        }

        private func opens(_ container: ModelContainer) throws -> Bool? {
            try KeyStartupDecision.sample(in: ModelContext(container)).opens(BlobEncryption().loadOrCreateKey())
        }

        @Test("an empty history gives no answer, so nothing is offered to wipe")
        @MainActor
        func whenThereIsNoHistory_thenNoAnswer() async throws {
            let container = try await store([])

            #expect(try opens(container) == nil)
        }

        @Test("a history this Mac's key opens answers yes")
        @MainActor
        func whenTheKeyOpensTheHistory_thenYes() async throws {
            let container = try await store(["a small clip", "another small clip"])

            #expect(try opens(container) == true)
        }

        @Test("a key that opens nothing answers no")
        @MainActor
        func whenAnotherKeyIsTried_thenNo() async throws {
            let container = try await store(["a small clip"])

            #expect(KeyStartupDecision.sample(in: ModelContext(container)).opens(SymmetricKey(size: .bits256)) == false)
        }

        @Test("only a history with nothing in it may pass over a key it cannot read")
        @MainActor
        func whenAnythingIsStored_thenTheOldKeyMatters() async throws {
            let empty = try await store([])
            let used = try await store(["a clip"])

            #expect(KeyStartupDecision.holdsNoHistory(in: ModelContext(empty)))
            #expect(!KeyStartupDecision.holdsNoHistory(in: ModelContext(used)))
        }

        @Test("rows without blobs do not crowd out encrypted blobs from the canary check")
        @MainActor
        func whenSmallestItemsLackBlobs_thenCanaryStillChecksEncryptedBlobs() async throws {
            let container = try await store(["real encrypted clip"])
            let context = ModelContext(container)
            for index in 0..<6 {
                context.insert(ClipboardItem(
                    type: .text,
                    previewText: "",
                    contentHash: "empty-\(index)",
                    byteSize: 0,
                    deviceID: "test",
                    sequenceNumber: Int64(index)
                ))
            }
            try context.save()

            #expect(try opens(container) == true)
        }
    }
}
