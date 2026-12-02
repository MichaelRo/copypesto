// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("The secret scan, with its heuristics relaxed for one text the person said is not a secret (ADR 0090)")
struct SecretScanRelaxingTests {
    @Test("a heuristic finding is dropped when relaxed and kept otherwise", arguments: [
        "k3v9P2xLqR8nA7Fz1JbWmYsTcUe5Hg6XnMpZjQ4D",
        "password: hunter2",
        "DB_PASSWORD=correct-horse-battery",
        "API_KEY=abcdef123456",
        "export GITHUB_TOKEN=\"abcdefghijkl\""
    ])
    func whenAHeuristicFinding_thenRelaxingDropsIt(text: String) {
        #expect(SensitiveContentDetector.detect(in: text) != nil)
        #expect(SensitiveContentDetector.detect(in: text, relaxingHeuristics: true) == nil)
    }

    @Test("a hard finding stays whatever the person said", arguments: [
        ("4242 4242 4242 4242", SensitivityCategory.creditCard),
        ("Card: 4242 4242 4242 4242 exp 12/30", .creditCard),
        ("123-45-6789", .ssn),
        ("ghp_abcdefghijklmnopqrstuvwxyz123456", .oauthToken),
        ("xoxb-12345-67890-abcdefghij", .oauthToken),
        ("AKIAIOSFODNN7EXAMPLE", .oauthToken),
        ("$2b$12$abcdefghijklmnopqrstuvwxyz0123456789ABCDEF", .password),
        ("$argon2id$v=19$m=65536,t=3,p=4$c2FsdHNhbHQ$aGFzaGhhc2hoYXNo", .password),
        (
            "-----BEGIN OPENSSH PRIVATE KEY-----\nb3BlbnNzaC1rZXktdjEAAAAA\n-----END OPENSSH PRIVATE KEY-----",
            .privateKey
        ),
        ("eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0In0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U", .jwt)
    ])
    func whenAHardFinding_thenRelaxingKeepsIt(text: String, category: SensitivityCategory) {
        #expect(SensitiveContentDetector.detect(in: text, relaxingHeuristics: true)?.category == category)
    }

    @Test("a vendor token further down a .env block is still found when the password line before it is relaxed")
    func whenAPasswordLineAndAVendorToken_thenTheTokenIsStillFound() {
        let text = "DB_PASSWORD=correct-horse\nSTRIPE=sk_" + "live_51HabcdefghijklmnopqrstuvwxYZ"
        #expect(SensitiveContentDetector.detect(in: text)?.category == .password)
        #expect(SensitiveContentDetector.detect(in: text, relaxingHeuristics: true)?.category == .oauthToken)
    }

    @Test("a text the person hid has a stable name and a mask that gives nothing away")
    func whenMarkedSecret_thenItsNameAndMaskAreFixed() {
        #expect(SensitivityCategory.markedSecret.rawValue == "marked_secret")
        #expect(SensitivityCategory(rawValue: "marked_secret") == .markedSecret)
        #expect(SensitiveContentDetector.localizedMask(for: .markedSecret, count: 42) == "••••")
        #expect(SensitiveContentDetector.markedSecret.category == .markedSecret)
        #expect(SensitiveContentDetector.markedSecret.maskedPreview == "••••")
    }

    @Test("Not a Secret is offered only for what a heuristic can have found", arguments: SensitivityCategory.allCases)
    func whenACategory_thenNotASecretIsOfferedOnlyForHeuristics(category: SensitivityCategory) {
        let offered: Set<SensitivityCategory> = [.apiKey, .password, .markedSecret]
        #expect(category.canBeShownByChoice == offered.contains(category))
    }
}
