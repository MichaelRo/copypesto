// SPDX-License-Identifier: MIT
import Foundation
import Testing

@Suite("Live queries over the history")
struct UnboundedQueryTests {
    /// The shelf filters sealed fields in memory, so it needs every clip, and gets them from `HistoryStore`, not a
    /// query.
    /// The quick menu sets its five-clip descriptor in `init` (`QuickMenuTests` pins it), and the Clip Inspector a
    /// descriptor of its one clip, by id, with a limit of one.
    private static let mayQueryEveryClip: Set<String> = ["QuickMenuView.swift", "ClipInspectorView.swift"]

    @Test(
        "no view holds a live query over every clip: the shelf reads HistoryStore, the rest bound the fetch"
    )
    func noViewButTheShelfQueriesEveryClip() throws {
        var offenders: [String] = []
        for file in try SourceTree.swiftFiles(in: "Features", minimum: 60)
            where !Self.mayQueryEveryClip.contains(file.lastPathComponent)
        {
            let text = try String(contentsOf: file, encoding: .utf8)
            for (number, line) in text.components(separatedBy: "\n").enumerated()
                where Self.isUnboundedClipQuery(line)
            {
                offenders.append("\(file.lastPathComponent):\(number + 1)")
            }
        }

        #expect(offenders.isEmpty, "an unbounded @Query over ClipboardItem: \(offenders.joined(separator: ", "))")
    }

    @Test("the scan recognises a query with no filter and no descriptor")
    func scanRecognisesTheShapes() {
        #expect(Self
            .isUnboundedClipQuery("    @Query(sort: \\ClipboardItem.timestamp) private var items: [ClipboardItem]"))
        #expect(Self.isUnboundedClipQuery("    @Query private var items: [ClipboardItem]"))
        #expect(!Self
            .isUnboundedClipQuery(
                "    @Query(filter: #Predicate<ClipboardItem> { $0.isPinned }) private var p: [ClipboardItem]"
            ))
        #expect(!Self.isUnboundedClipQuery("    @Query(Self.recent) private var items: [ClipboardItem]"))
        #expect(!Self.isUnboundedClipQuery("    @Query(View.candidatesDescriptor) private var items: [ClipboardItem]"))
        #expect(!Self.isUnboundedClipQuery("    @Query(sort: \\Pinboard.sortOrder) private var pinboards: [Pinboard]"))
    }

    private static let mayFetchEveryClip: Set<String> = [
        "AppDelegate+UITest.swift",
        "AppDelegate+MarketingBackdrop.swift",
        "MobileSeed.swift"
    ]

    @Test("no view or UI controller performs an unbounded fetch(FetchDescriptor<ClipboardItem>())")
    func noViewFetchesEveryClipUnbounded() throws {
        var offenders: [String] = []
        for (folder, minimum) in [("Features", 60), ("Mobile", 30), ("App", 20), ("Shared", 5)] {
            for file in try SourceTree.swiftFiles(in: folder, minimum: minimum)
                where !Self.mayFetchEveryClip.contains(file.lastPathComponent)
            {
                let text = try String(contentsOf: file, encoding: .utf8)
                for (number, line) in text.components(separatedBy: "\n").enumerated() {
                    let code = line.trimmingCharacters(in: .whitespaces)
                    if !code.hasPrefix("//"), code.contains("fetch(FetchDescriptor<ClipboardItem>())") {
                        offenders.append("\(file.lastPathComponent):\(number + 1)")
                    }
                }
            }
        }
        #expect(offenders.isEmpty, "unbounded ClipboardItem fetch in UI layer: \(offenders.joined(separator: ", "))")
    }

    @Test("every production pesto-…- temp folder prefix in Sources is listed in PestoTempFolders")
    func everyTempFolderPrefixIsSwept() throws {
        let inventoryURL = SourceTree.sources.appendingPathComponent("Core/Runtime/PestoTempFolders.swift")
        let inventoryText = try String(contentsOf: inventoryURL, encoding: .utf8)
        let pattern = try NSRegularExpression(pattern: #""(pesto-[a-z]+-)""#)
        let allowedUnswept: Set = [
            "pesto-test-",
            "pesto-seed-",
            "pesto-latency-",
            "pesto-lunch-",
            "pesto-pair-",
            "pesto-backup-"
        ]
        var missing: [String] = []
        for file in try SourceTree.everySwiftFile() {
            let text = try String(contentsOf: file, encoding: .utf8)
            for (number, line) in text.components(separatedBy: "\n").enumerated()
                where line.contains("temporaryDirectory") || line.contains("folderPrefix")
            {
                let range = NSRange(line.startIndex..., in: line)
                for match in pattern.matches(in: line, range: range) {
                    guard let swiftRange = Range(match.range(at: 1), in: line) else { continue }
                    let prefix = String(line[swiftRange])
                    if allowedUnswept.contains(prefix) { continue }
                    if !inventoryText.contains("\"\(prefix)\"") {
                        missing.append("\(prefix) (\(file.lastPathComponent):\(number + 1))")
                    }
                }
            }
        }
        #expect(missing.isEmpty, "temp folder prefix missing from PestoTempFolders: \(missing.joined(separator: ", "))")
    }

    private static func isUnboundedClipQuery(_ line: String) -> Bool {
        let code = line.trimmingCharacters(in: .whitespaces)
        guard !code.hasPrefix("//"), code.contains("@Query"), code.contains("ClipboardItem") else { return false }
        return !code.contains("filter:") && !code.contains("@Query(Self.")
            && !code.contains("Descriptor")
    }
}
