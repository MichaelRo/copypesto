// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// Sync is only ever your own devices. "Group" reads as people and sharing, so no sentence a person can read calls
/// what the devices keep matching a "group" (it is "sync", and "your other devices"). Code names such as `SyncGroup`
/// and comments are internal and stay.
@Suite("Sync wording")
struct SyncWordingTests {
    private static let bannedPattern =
        #"sync(?:ing)? group|\bin the group\b|\bthe group (?:has|changed)\b|\bfinds the group\b"#
    private static let otherMacsPattern = #"\b(?:other|another|one|new|both|your|every|each|a|any) Macs?\b|\bMacs\b"#
    private static let literalPattern = #""(?:[^"\\]|\\.)*""#

    private static func regex(_ pattern: String) throws -> NSRegularExpression {
        try NSRegularExpression(pattern: pattern, options: .caseInsensitive)
    }

    private static func matches(_ pattern: NSRegularExpression, _ text: String) -> Bool {
        pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func offenders(in files: [URL], matching pattern: NSRegularExpression) throws -> [String] {
        let literal = try regex(literalPattern)
        var offenders: [String] = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for (number, line) in text.components(separatedBy: "\n").enumerated() {
                if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }
                for match in literal.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                    guard let found = Range(match.range, in: line) else { continue }
                    let spoken = String(line[found])
                    if matches(pattern, spoken) {
                        offenders.append("\(file.lastPathComponent):\(number + 1) \(spoken)")
                    }
                }
            }
        }
        return offenders
    }

    @Test("no string a person can read in the app calls sync a group")
    func appStrings() throws {
        var files: [URL] = []
        for (folder, minimum) in [("Features", 50), ("App", 10), ("Core", 100), ("Mobile", 3)] {
            files += try SourceTree.swiftFiles(in: folder, minimum: minimum)
        }
        let found = try Self.offenders(in: files, matching: Self.regex(Self.bannedPattern))
        #expect(found.isEmpty, "\(found.joined(separator: "; "))")
    }

    @Test("the Mac's sync screens call the others devices, because an iPhone or iPad syncs with a Mac too")
    func whenTheMacTalksAboutSync_thenTheOthersAreDevices() throws {
        // DataCardCopy's two sync lines are pinned word for word in DataPaneCardsTests; its backup lines rightly say
        // Mac.
        let files = try SourceTree.swiftFiles(in: "Features", minimum: 50)
            .filter { $0.lastPathComponent.hasPrefix("Sync") }
        #expect(files.count >= 5)
        let found = try Self.offenders(in: files, matching: Self.regex(Self.otherMacsPattern))
        #expect(found.isEmpty, "\(found.joined(separator: "; "))")
    }

    @Test("the devices pattern catches each way a sentence names other Macs, and lets this Mac pass")
    func whenThePatternReadsSamples_thenOnlyOtherMacsMatch() throws {
        let pattern = try Self.regex(Self.otherMacsPattern)
        for offender in ["your other Macs", "Ask another Mac", "A Mac you removed", "on any Mac", "the Macs in sync"] {
            #expect(Self.matches(pattern, offender), "\(offender)")
        }
        for fine in ["Unlock the Mac", "This Mac needs the key", "on this Mac", "Pesto for Mac"] {
            #expect(!Self.matches(pattern, fine), "\(fine)")
        }
    }

    @Test("the README and the guide do not call sync a group either")
    func documents() throws {
        let root = SourceTree.repositoryRoot
        var files = [root.appendingPathComponent("README.md")]
        let guide = root.appendingPathComponent("docs/guide")
        files += try FileManager.default.contentsOfDirectory(at: guide, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "md" }
        let banned = try Self.regex(Self.bannedPattern)
        var offenders: [String] = []
        for file in files where try Self.matches(banned, String(contentsOf: file, encoding: .utf8)) {
            offenders.append(file.lastPathComponent)
        }
        #expect(offenders.isEmpty, "\(offenders.joined(separator: ", "))")
    }
}
