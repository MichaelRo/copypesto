// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// Automatic update checks only happen if the app's Info.plist asks Sparkle for them and names a feed; nothing else
/// tested that the shipped plist does, so a plist edit could have turned updates off without a failing test.
@Suite("Updates are checked automatically")
struct UpdateCheckConfigTests {
    private func plist() throws -> [String: Any] {
        let url = SourceTree.sources.appendingPathComponent("Resources/Info.plist")
        let data = try Data(contentsOf: url)
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    @Test("Sparkle is told to check by itself")
    func automaticChecksAreOn() throws {
        #expect(try plist()["SUEnableAutomaticChecks"] as? Bool == true)
    }

    @Test("the feed is the project's own host, over https, and updates are signed")
    func theFeedIsOurs() throws {
        let info = try plist()
        let feed = try #require((info["SUFeedURL"] as? String).flatMap(URL.init(string:)))
        #expect(feed.scheme == "https")
        #expect(feed.host == "copypesto.net")
        #expect(!(info["SUPublicEDKey"] as? String ?? "").isEmpty, "an update must be signed")
    }

    @Test("the app declares its category, so the Finder and Launchpad file it under Productivity")
    func theAppHasACategory() throws {
        #expect(try plist()["LSApplicationCategoryType"] as? String == "public.app-category.productivity")
    }

    @Test("Copy to Pesto is offered in the Services menu for selected text, and calls the provider by name")
    func theServiceIsDeclared() throws {
        let services = try #require(try plist()["NSServices"] as? [[String: Any]])
        let copy = try #require(services.first { ($0["NSMessage"] as? String) == "copyToPesto" })
        #expect((copy["NSMenuItem"] as? [String: String])?["default"] == "Copy to Pesto")
        #expect((copy["NSSendTypes"] as? [String])?.contains("NSStringPboardType") == true)
        #expect((copy["NSSendTypes"] as? [String])?.contains("public.utf8-plain-text") == true)
        #expect(copy["NSPortName"] as? String == "Pesto")
        #expect(copy["NSRequiredContext"] is [String: Any])
    }

    @Test("the two AppleScript commands that list things return valid DTD list types")
    func listCommandsReturnLists() throws {
        let sdefURL = SourceTree.sources.appendingPathComponent("Resources/Pesto.sdef")
        let sdef = try String(contentsOf: sdefURL, encoding: .utf8)
        for command in ["search history", "list collections"] {
            let start = try #require(sdef.range(of: "<command name=\"\(command)\""))
            let end = try #require(sdef.range(of: "</command>", range: start.upperBound..<sdef.endIndex))
            let block = sdef[start.lowerBound..<end.upperBound]
            #expect(block.contains(#"<type type="text" list="yes"/>"#), "\(command)")
            #expect(!block.contains(#"<result type="text" list="yes""#), "\(command)")
        }
        let lint = Process()
        lint.executableURL = URL(fileURLWithPath: "/usr/bin/xmllint")
        lint.arguments = ["--noout", "--valid", sdefURL.path]
        let stderr = Pipe()
        lint.standardError = stderr
        try lint.run()
        lint.waitUntilExit()
        let message = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        #expect(lint.terminationStatus == 0, "Pesto.sdef failed DTD validation: \(message)")
    }

    @Test("borderless panels never measure with SafeHostingView.fittingSize (returns zero on macOS 15)")
    func noFittingSizeInSources() throws {
        var hits: [String] = []
        for file in try SourceTree.everySwiftFile() {
            let text = try String(contentsOf: file, encoding: .utf8)
            for (index, line) in text.components(separatedBy: "\n").enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") { continue }
                if line.contains(".fittingSize") {
                    hits.append("\(SourceTree.relativePath(file)):\(index + 1)")
                }
            }
        }
        #expect(hits.isEmpty, "Use SafeHostingView.measuredSize(pesto:in:) instead of .fittingSize: \(hits)")
    }

    @Test("Control Center's OpenPestoIntent is not discoverable so Shortcuts shows only one Open Pesto")
    func controlIntentIsNotDiscoverable() throws {
        let control = try String(
            contentsOf: SourceTree.sources.appendingPathComponent("Controls/OpenPestoControl.swift"),
            encoding: .utf8
        )
        #expect(control.contains("static let isDiscoverable = false"))
    }
}
