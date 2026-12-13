// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import PestoCore
@testable import PestoMobile

@Suite("PR #341 mobile text-edit and secret-choice twin fixes")
@MainActor
struct MobilePR341FixesTests {
    @Test("canEditText rejects image, oversized, and concealed clips without faulting external blobs")
    func whenClipIsImageOrOversizedOrConcealed_thenCanEditTextReturnsFalse() async throws {
        let library = try await MobileTestLibrary()

        let pictureData = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        try await library.service.ingest(#require(
            ClipCapture.picture(pictureData, typeIdentifier: UTType.png.identifier)
        ))
        let imageItem = try await library.settle()
        #expect(!library.state.canEditText(imageItem))

        let oversizedText = String(repeating: "a", count: TextEditPolicy.maxEditableBytes + 1)
        try await library.service.ingest(#require(ClipCapture.text(oversizedText)))
        let oversizedItem = try await library.settle()
        #expect(!library.state.canEditText(oversizedItem))

        try await library.service.ingest(#require(ClipCapture.text("4111 1111 1111 1111")))
        let secretItem = try await library.settle()
        #expect(!library.state.canEditText(secretItem))

        let plainItem = try await library.add("editable words")
        #expect(library.state.canEditText(plainItem))
    }

    @Test("treatAsSecret(ids:) skips twins that are already secret and does not hit the 5s drawAgain timeout")
    func whenTreatAsSecretSelectionHasAlreadySecretTwin_thenReturnsPromptlyWithoutTimeout() async throws {
        let library = try await MobileTestLibrary()
        let first = try await library.add("shared lunch words")
        let second = try await library.add("other words")
        #expect(await library.state.editText(of: second, to: "shared lunch words"))
        try await library.refreshed()

        let context = ModelContext(library.service.modelContainer)
        let firstID = first.id
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == firstID })
        descriptor.fetchLimit = 1
        let storedFirst = try #require(context.fetch(descriptor).first)
        storedFirst.sensitivityRaw = SensitivityCategory.apiKey.rawValue
        try context.saveOrRollback()
        try await library.refreshed()

        let start = ContinuousClock.now
        await library.state.treatAsSecret(ids: [second.id])
        let elapsed = ContinuousClock.now - start

        #expect(elapsed < .seconds(2))
        try await library.refreshed()
        #expect(library.store.item(for: second.id)?.sensitivityRaw != nil)
    }

    @Test("applySecretChoice skips twins not matching the target choice and completes promptly")
    func whenApplySecretChoiceHasTwinAlreadyInTargetState_thenReturnsPromptlyWithoutTimeout() async throws {
        let library = try await MobileTestLibrary()
        let first = try await library.add("shared secret choice words")
        let second = try await library.add("temporary words")
        #expect(await library.state.editText(of: second, to: "shared secret choice words"))
        try await library.refreshed()

        let context = ModelContext(library.service.modelContainer)
        let firstID = first.id
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == firstID })
        descriptor.fetchLimit = 1
        let storedFirst = try #require(context.fetch(descriptor).first)
        storedFirst.sensitivityRaw = SensitivityCategory.apiKey.rawValue
        try context.saveOrRollback()
        try await library.refreshed()

        let start = ContinuousClock.now
        await library.state.treatAsSecret(second)
        let elapsed = ContinuousClock.now - start

        #expect(elapsed < .seconds(2))
        try await library.refreshed()
        #expect(library.store.item(for: second.id)?.sensitivityRaw != nil)
    }
}
