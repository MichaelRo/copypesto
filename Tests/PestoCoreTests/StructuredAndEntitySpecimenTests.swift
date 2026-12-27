// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("StructuredTextPreview and EntityCardSpecimen (instant + ingest-cached)")
struct StructuredAndEntitySpecimenTests {
    @Test("StructuredTextPreview parses headings, checklists, bullets, quotes, and inline bold/code")
    func whenMarkdownParsed_thenExtractsAllEditorialBlocks() throws {
        let md = """
        ## Release Checklist
        - [x] Fix **broken** symbols
        - [ ] Ship `CardSpecimen`
        - Hanging bullet
        > Calm typography wins
        """
        let preview = try #require(StructuredTextPreview.parse(md))
        #expect(preview.hasStructure)
        #expect(preview.blocks.count == 5)
        #expect(preview.blocks[0] == .heading(level: 2, spans: [.plain("Release Checklist")]))
        #expect(preview.blocks[1] == .checklist(
            checked: true,
            spans: [.plain("Fix "), .bold("broken"), .plain(" symbols")]
        ))
        #expect(preview.blocks[2] == .checklist(
            checked: false,
            spans: [.plain("Ship "), .code("CardSpecimen")]
        ))
        #expect(preview.blocks[3] == .bullet(marker: "\u{2022}", spans: [.plain("Hanging bullet")]))
        #expect(preview.blocks[4] == .quote(spans: [.plain("Calm typography wins")]))

        #expect(StructuredTextPreview.parse("Plain ordinary sentence with no structure.") == nil)
    }

    @Test("StructuredTextPreview stays linear on adversarial unclosed backticks and asterisks")
    func whenAdversarialInlineDelimitersParsed_thenCompletesInLinearTime() throws {
        let adversarial = "- " + String(repeating: "`", count: 250) + String(repeating: "**", count: 120)
        let preview = try #require(StructuredTextPreview.parse(adversarial))
        #expect(preview.blocks.count == 1)
    }

    @Test("EntityCardSpecimen parses standalone email, UPS tracking, phone, and coordinates instantaneously")
    func whenStandaloneEntitiesParsed_thenReturnsExpectedSpecimens() {
        #expect(EntityCardSpecimen.parseInstant("orders@copypesto.net") == .email(
            local: "orders", domain: "copypesto.net"
        ))
        #expect(EntityCardSpecimen.parseInstant("1Z999AA10123456784") == .tracking(
            carrier: "UPS", grouped: "1Z99 9AA1 0123 45", lastFour: "6784"
        ))
        #expect(EntityCardSpecimen.parseInstant("1Z999AA10123456789") == nil, "invalid UPS check digit rejected")
        #expect(EntityCardSpecimen.parseInstant("+1 415 555 0199") == .phone(prefix: "+1", body: "415 555 0199"))
        #expect(EntityCardSpecimen.parseInstant("37.7749, -122.4194") == .coordinates(
            latitude: "37.7749\u{00B0} N", longitude: "122.4194\u{00B0} W"
        ))
    }

    @Test("CardEntityHintExtractor extracts ingest-cached street address and dated event calendar tile")
    func whenIngestHintExtracted_thenParsesAddressAndEventDate() throws {
        let address = try #require(CardEntityHintExtractor.extract(from: "1600 Amphitheatre Pkwy, Mountain View"))
        #expect(address == .address(street: "1600 Amphitheatre Pkwy", locality: "Mountain View"))

        let event = try #require(CardEntityHintExtractor.extract(from: "Dentist appointment on May 14 at 3:30 PM"))
        if case let .eventDate(month, day, _, timeText, title) = event {
            #expect(month == "MAY")
            #expect(day == "14")
            #expect(timeText != nil)
            #expect(title.contains("Dentist"))
        } else {
            Issue.record("Expected eventDate specimen, got \(event)")
        }

        // Plain prose, OTP, or combining-cluster bombs must yield nil.
        #expect(CardEntityHintExtractor.extract(from: "482910") == nil)
        #expect(CardEntityHintExtractor.extract(from: "Just a normal note without dates or addresses") == nil)
        let huge = "1600 Main St, " + "e" + String(repeating: "\u{301}", count: 1000)
        #expect(CardEntityHintExtractor.extract(from: huge) == nil)
    }

    @Test("entityHint is cleared on Treat as Secret and recomputed or cleared on text edits")
    func whenClipMarkedSecretOrEdited_thenEntityHintStaysConsistent() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let service = StorageService(modelContainer: container)
        let capture = PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text",
            payload: Data("1600 Amphitheatre Pkwy, Mountain View".utf8),
            payloadString: "1600 Amphitheatre Pkwy, Mountain View",
            frontmostBundleID: "com.apple.Notes",
            timestamp: .now,
            contentHash: "addr-hash-1",
            isRemote: false,
            isConcealed: false
        )
        try await service.ingest(capture)
        func fetchFirst() throws -> ClipboardItem? {
            let ctx = ModelContext(container)
            return try ctx.fetch(FetchDescriptor<ClipboardItem>()).first
        }
        let inserted = try #require(try fetchFirst())
        #expect(
            inserted.metadata.entityHint
                == EntityCardSpecimen.address(street: "1600 Amphitheatre Pkwy", locality: "Mountain View")
        )

        // Edit to plain prose -> entityHint cleared.
        _ = try await service.updateText(id: inserted.id, text: "Plain prose without any address or date")
        let afterPlainEdit = try #require(try fetchFirst())
        #expect(afterPlainEdit.metadata.entityHint == nil)

        // Edit back to an address -> entityHint recomputed.
        _ = try await service.updateText(id: inserted.id, text: "742 Evergreen Ave, Springfield")
        let afterAddrEdit = try #require(try fetchFirst())
        #expect(
            afterAddrEdit.metadata.entityHint
                == EntityCardSpecimen.address(street: "742 Evergreen Ave", locality: "Springfield")
        )

        // Treat as Secret -> entityHint cleared.
        _ = try await service.treatAsSecret(id: inserted.id)
        let afterSecret = try #require(try fetchFirst())
        #expect(afterSecret.metadata.entityHint == nil)
    }
}
