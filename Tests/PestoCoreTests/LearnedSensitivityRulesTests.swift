// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("What Pesto learns from a person's sensitivity choices (ADR 0090)")
struct LearnedSensitivityRulesTests {
    private let day = Date(timeIntervalSince1970: 1_800_000_000)
    private let key = "k3v9P2xLqR8nA7Fz1JbWmYsTcUe5Hg6XnMpZjQ4D"

    private func rule(_ kind: LearnedSensitivityRule.Kind, _ key: String, at offset: TimeInterval = 0)
        -> LearnedSensitivityRule
    {
        LearnedSensitivityRule(kind: kind, key: key, learnedAt: day.addingTimeInterval(offset))
    }

    // MARK: The rules

    @Test("the newer of two contradicting rules about one site stands")
    func whenCoverThenShow_thenShowStands() {
        let rules = LearnedSensitivityRules([rule(.coverHost, "example.com"), rule(.showHost, "example.com", at: 1)])
        #expect(rules.all.map(\.kind) == [.showHost])
        #expect(rules.contains(.showHost, "example.com"))
        #expect(!rules.contains(.coverHost, "example.com"))
    }

    @Test("a site and a text with the same key are different things")
    func whenASiteAndATextShareAKey_thenBothStay() {
        let rules = LearnedSensitivityRules([rule(.coverHost, "same"), rule(.secretValue, "same", at: 1)])
        #expect(rules.all.count == 2)
    }

    @Test("past 500 rules the oldest learned is forgotten")
    func whenOverTheCap_thenTheOldestGoes() {
        let many = (0...LearnedSensitivityRules.maxCount).map {
            rule(.secretValue, "hash-\($0)", at: TimeInterval($0))
        }
        let rules = LearnedSensitivityRules(many)
        #expect(rules.all.count == LearnedSensitivityRules.maxCount)
        #expect(!rules.contains(.secretValue, "hash-0"))
        #expect(rules.contains(.secretValue, "hash-\(LearnedSensitivityRules.maxCount)"))
    }

    @Test("past the cap a rule that shows is forgotten before an older rule that hides")
    func whenOverTheCap_thenRulesThatShowGoFirst() {
        let hides = [rule(.secretValue, "kept-text", at: 0), rule(.coverHost, "kept.example", at: 1)]
        let shows = (0..<LearnedSensitivityRules.maxCount).map {
            rule(.notSecretValue, "shown-\($0)", at: TimeInterval($0 + 2))
        }

        let rules = LearnedSensitivityRules(hides + shows)

        #expect(rules.all.count == LearnedSensitivityRules.maxCount)
        #expect(rules.contains(.secretValue, "kept-text"))
        #expect(rules.contains(.coverHost, "kept.example"))
        #expect(!rules.contains(.notSecretValue, "shown-0"))
        #expect(!rules.contains(.notSecretValue, "shown-1"))
    }

    @Test("past the cap an Always Cover Clips from an App rule outlives every learned rule, even when it is the oldest")
    func whenOverTheCap_thenAnAppCoverIsKept() {
        let appCover = rule(.coverApp, "com.example.chat", at: 0)
        let learned = (0..<LearnedSensitivityRules.maxCount).map {
            rule(.secretValue, "hash-\($0)", at: TimeInterval($0 + 1))
        }

        let rules = LearnedSensitivityRules([appCover] + learned)

        #expect(rules.all.count == LearnedSensitivityRules.maxCount)
        #expect(rules.contains(.coverApp, "com.example.chat"))
        #expect(!rules.contains(.secretValue, "hash-0"))
    }

    @Test("a change and its inverse leave the rules as they were")
    func whenAChangeIsInverted_thenTheRulesComeBack() {
        let before = LearnedSensitivityRules([rule(.showHost, "example.com")])
        let change = LearnedSensitivityJudge.change(
            markingLink: "https://example.com/a", sensitive: true, rules: before, at: day.addingTimeInterval(5),
            sourceAppName: "Safari"
        )
        let after = before.applying(change)
        #expect(after.contains(.coverHost, "example.com"))
        #expect(after.applying(change.inverted) == before)
    }

    @Test("a rule of a kind a later version added is dropped, and the rest of the file still reads")
    func whenAFileHoldsAnUnknownKind_thenTheOthersStillRead() throws {
        let json = #"{"rules":[{"kind":"coverFuture","key":"com.x","learnedAt":0},"#
            + #"{"kind":"coverHost","key":"example.com","learnedAt":0}]}"#
        let rules = try JSONDecoder().decode(LearnedSensitivityRules.self, from: Data(json.utf8))
        #expect(rules.all.map(\.key) == ["example.com"])
    }

    // MARK: Judging

    @Test("with no rules the judge is the scan and the detector")
    func whenNoRules_thenTheJudgeIsThePlainScan() {
        #expect(LearnedSensitivityJudge.secret(in: key, contentHash: "h", rules: .empty)?.category == .apiKey)
        #expect(LearnedSensitivityJudge.secret(in: "hello", contentHash: "h", rules: .empty) == nil)
        #expect(LearnedSensitivityJudge.isExplicitLink("https://example.com/porn/video", rules: .empty))
    }

    @Test("a text the person hid is masked; one they showed skips only the heuristics")
    func whenTextRules_thenOnlyThatExactTextIsJudgedDifferently() {
        let rules = LearnedSensitivityRules([
            rule(.secretValue, "hidden"), rule(.notSecretValue, "shown"), rule(.notSecretValue, "card")
        ])
        #expect(LearnedSensitivityJudge.secret(in: "lunch at noon", contentHash: "hidden", rules: rules)?
            .category == .markedSecret)
        #expect(LearnedSensitivityJudge.secret(in: key, contentHash: "shown", rules: rules) == nil)
        #expect(LearnedSensitivityJudge.secret(in: key, contentHash: "other", rules: rules)?.category == .apiKey)
        #expect(LearnedSensitivityJudge.secret(in: "4242 4242 4242 4242", contentHash: "card", rules: rules)?
            .category == .creditCard)
    }

    @Test("a covered site is covered, a shown site skips the address words, the built-in list always wins")
    func whenSiteRules_thenLinksFollowThem() {
        let rules = LearnedSensitivityRules([
            rule(.coverHost, "news.example"), rule(.showHost, "example.com"), rule(.showHost, "pornhub.com")
        ])
        #expect(LearnedSensitivityJudge.isExplicitLink("https://www.news.example/today", rules: rules))
        #expect(!LearnedSensitivityJudge.isExplicitLink("https://example.com/porn/video", rules: rules))
        #expect(LearnedSensitivityJudge.isExplicitLink("https://pornhub.com/v", rules: rules))
        #expect(LearnedSensitivityJudge.isExplicitLink("https://other.com/porn/video", rules: rules))
        #expect(!LearnedSensitivityJudge.isExplicitLink("https://apple.com", rules: rules))
    }

    @Test("a host is keyed without case, a leading www. or a trailing dot", arguments: [
        "https://WWW.Example.com./path", "http://example.com", "https://www.example.com"
    ])
    func whenAHostIsSpelledDifferently_thenItIsOneKey(url: String) {
        #expect(LearnedSensitivityJudge.host(of: url) == "example.com")
    }

    @Test("text that is not an address has no host", arguments: ["", "example.com", "not a url"])
    func whenNotAnAddress_thenNoHost(text: String) {
        #expect(LearnedSensitivityJudge.host(of: text) == nil)
    }

    // MARK: Teaching

    @Test("Mark as Not Sensitive on a site the address words flagged teaches Show this site")
    func whenNotSensitiveOnAWordFlaggedLink_thenShowThisSite() {
        let change = LearnedSensitivityJudge.change(
            markingLink: "https://example.com/porn/video", sensitive: false, rules: .empty, at: day, sourceAppName: nil
        )
        #expect(change.added.map(\.kind) == [.showHost])
        #expect(change.added.first?.key == "example.com")
    }

    @Test("Mark as Not Sensitive on a site the built-in list or a host stem flags teaches nothing", arguments: [
        "https://pornhub.com/v", "https://myhentaisite.example/a"
    ])
    func whenNotSensitiveOnABuiltInSite_thenNothingIsTaught(url: String) {
        let change = LearnedSensitivityJudge.change(
            markingLink: url, sensitive: false, rules: .empty, at: day, sourceAppName: nil
        )
        #expect(change.isEmpty)
    }

    @Test("Mark as Not Sensitive on a link only a learned rule covered takes that rule back")
    func whenNotSensitiveOnARuleCoveredLink_thenTheRuleGoes() {
        let rules = LearnedSensitivityRules([rule(.coverHost, "news.example")])
        let change = LearnedSensitivityJudge.change(
            markingLink: "https://news.example/today", sensitive: false, rules: rules, at: day, sourceAppName: nil
        )
        #expect(change.added.isEmpty)
        #expect(change.removed.map(\.kind) == [.coverHost])
    }

    @Test("Treat as Secret replaces Not a Secret for the same text, and teaches once")
    func whenTreatAsSecret_thenSecretValueReplacesNotSecret() {
        let rules = LearnedSensitivityRules([rule(.notSecretValue, "h")])
        let change = LearnedSensitivityJudge.change(hidingTextWithHash: "h", rules: rules, at: day, sourceAppName: nil)
        #expect(change.added.map(\.kind) == [.secretValue])
        #expect(change.removed.map(\.kind) == [.notSecretValue])
        #expect(LearnedSensitivityJudge.change(
            hidingTextWithHash: "h", rules: rules.applying(change), at: day, sourceAppName: nil
        ).isEmpty)
    }

    @Test("Not a Secret teaches the heuristics to skip a text only when they would mask it")
    func whenNotASecret_thenItTeachesOnlyWhatIsNeeded() {
        let rules = LearnedSensitivityRules([rule(.secretValue, "h")])
        let flagged = LearnedSensitivityJudge.change(
            showingTextWithHash: "h", heuristicsFlagIt: true, rules: rules, at: day, sourceAppName: nil
        )
        #expect(flagged.added.map(\.kind) == [.notSecretValue])
        #expect(flagged.removed.map(\.kind) == [.secretValue])
        let unflagged = LearnedSensitivityJudge.change(
            showingTextWithHash: "h", heuristicsFlagIt: false, rules: rules, at: day, sourceAppName: nil
        )
        #expect(unflagged.added.isEmpty)
        #expect(unflagged.removed.map(\.kind) == [.secretValue])
    }
}
