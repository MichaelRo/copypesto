// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation

/// Libraries made up for a UI test: the import menu opens a file panel, which a test cannot drive, so a UI-test launch
/// can name one of these (`RuntimeConfiguration.importFixture`) and the sheet shows it. Paste's is also what the
/// website's video of an import brings in.
public enum ImportFixture {
    public static func preview(named name: String, now: Date = .now) -> ImportPreview? {
        func record(_ daysAgo: Double, _ pinboard: String? = nil, text: String) -> PasteImportRecord {
            PasteImportRecord(
                pinboard: pinboard, title: nil, timestamp: now.addingTimeInterval(-daysAgo * 86_400),
                sourceBundleID: nil, representations: [.init(
                    uti: "public.utf8-plain-text", dataBase64: Data(text.utf8).base64EncodedString()
                )]
            )
        }
        func preview(_ appName: String, _ records: [PasteImportRecord], leftOut: ImportLeftOut = .init())
            -> ImportPreview
        {
            ImportPreview(
                appName: appName, library: ClipboardAppLibrary(records: records, leftOut: leftOut),
                retention: .default, existing: [], now: now
            )
        }
        let history = [
            record(2, text: "Two big bunches of basil"), record(10, text: "The market opens at 8 on Saturday"),
            record(400, text: "Last year\u{2019}s menu")
        ]
        switch name {
        case "maccy":
            let pins = [
                record(1, "Pinned in Maccy", text: "Pine nuts, 30 g"), record(
                    3,
                    "Pinned in Maccy",
                    text: "Table for six"
                )
            ]
            return preview("Maccy", pins + history, leftOut: ImportLeftOut(.unreadable, 1))
        case "alfred":
            return preview("Alfred", history, leftOut: ImportLeftOut(.unreadable, 2))
        case "paste":
            return preview("Paste", [
                record(1, "Recipes", text: "Trofie al pesto, for four"),
                record(2, "Recipes", text: "Focaccia: 500 g flour, 400 g water, 10 g salt"),
                record(3, "Recipes", text: "Save a cup of the pasta water."),
                record(4, "Recipes", text: "Garlic: one clove. Nonna says two.")
            ] + history)
        case "paste-over-cap":
            return ImportPreview(
                appName: "Paste", plan: overCapPlan(now: now), source: ImportRecordList(records: [])
            )
        default:
            return nil
        }
    }

    /// A Paste library of 30,000 clips, of which the cap and the retention setting leave 4,200: 1,000 in pinboards and
    /// the newest 3,200.
    static func overCapPlan(now: Date) -> PasteImportPlan {
        func entry(_ key: Int64, daysAgo: Double, board: String?) -> PasteImportPlan.Entry {
            .init(
                snippetKey: key, dataKey: key, bytes: 1000, timestamp: now.addingTimeInterval(-daysAgo * 86_400),
                pinboard: board
            )
        }
        let boards = (0..<1000).map { entry(Int64($0), daysAgo: 100 + Double($0) / 100, board: "Commands") }
        let history = (0..<3200).map { entry(Int64(10_000 + $0), daysAgo: Double($0) / 120, board: nil) }
        return PasteImportPlan(
            pinboards: boards, history: history, libraryClips: 30_000, leftOut: ImportLeftOut(),
            pinboardsLeftByCap: 0, historyLeftByCap: 0, historyTooOld: 9000, historyOverLimit: 16_800,
            displacedExisting: 0
        )
    }

    /// The file `Other File…` reads in a UI test, where the file panel cannot be driven.
    public static let otherFileName = "clips-export.csv"
    public static let otherFileCSV = Data(
        "Content,Copied at,Pinned\nStandup notes,2026-01-02,no\nhttps://copypesto.net,2026-01-03,yes\n,2026-01-04,no\n"
            .utf8
    )

    /// The names in a fixture value: one app, or several separated by commas.
    public static func names(in value: String?) -> [String] {
        (value ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The library a fixture value holds for the app called `appName`, if it names that app.
    public static func preview(forApp appName: String, in value: String?, now: Date = .now) -> ImportPreview? {
        names(in: value).lazy.compactMap { preview(named: $0, now: now) }.first { $0.appName == appName }
    }

    /// The fixture a UI-test launch asked for, or nil in every other launch.
    public static var requested: String? {
        let configuration = RuntimeConfiguration.current
        return configuration.mode == .uiTest ? configuration.importFixture : nil
    }
}
#endif
