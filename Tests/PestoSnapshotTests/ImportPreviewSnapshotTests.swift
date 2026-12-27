// SPDX-License-Identifier: MIT
import AppKit
import SnapshotTesting
import SwiftUI
import XCTest
@testable import Pesto
@testable import PestoCore

/// What an import says before it starts: what comes in, what stays behind and why (ADR 0011).
@MainActor
final class ImportPreviewSnapshotTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_790_000_007)

    private func record(_ text: String, daysAgo: Double, board: String? = nil, isLocked: Bool = false)
        -> PasteImportRecord
    {
        var record = PasteImportRecord(
            pinboard: board, title: nil, timestamp: now.addingTimeInterval(-daysAgo * 86_400), sourceBundleID: nil,
            representations: [.init(
                uti: "public.utf8-plain-text", dataBase64: Data(text.utf8).base64EncodedString()
            )]
        )
        record.isPinboardLocked = isLocked
        return record
    }

    private func snapshot(
        _ library: ClipboardAppLibrary, height: CGFloat, scheme: ColorScheme = .light, testName: String = #function
    ) {
        let preview = ImportPreview(
            appName: "Paste", library: library,
            retention: RetentionPolicy(maxAge: 30 * 86_400, maxItemCount: 1000, maxTotalBytes: .max), existing: [],
            now: now
        )
        let sheet = ImportPreviewSheet(preview: preview, onCancel: {}, onImport: { _ in })
            .frame(height: height, alignment: .top)
            .background(scheme == .dark ? Color(white: 0.16) : Color(white: 0.96))
            .environment(\.colorScheme, scheme)
        let controller = NSHostingController(rootView: sheet.inBrandAccent())
        controller.view.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        withSnapshotTesting(record: .missing) {
            assertSnapshot(
                of: controller, as: .image(size: CGSize(width: 420, height: height)), testName: testName
            )
        }
    }

    private var everything: ClipboardAppLibrary {
        var leftOut = ImportLeftOut(.missingFile, 2)
        leftOut.add(.concealed, 3)
        leftOut.add(.tooLarge)
        leftOut.add(.sample, 5)
        return ClipboardAppLibrary(
            records: (0..<8).map { record("recipe \($0)", daysAgo: 1, board: "Recipes") }
                + (0..<2).map { record("private \($0)", daysAgo: 1, board: "Private", isLocked: true) }
                + (0..<40).map { record("clip \($0)", daysAgo: Double($0)) },
            leftOut: leftOut
        )
    }

    func test_everythingLight() {
        snapshot(everything, height: 500)
    }

    func test_everythingDark() {
        snapshot(everything, height: 500, scheme: .dark)
    }

    func test_nothingNew() {
        snapshot(ClipboardAppLibrary(records: [], leftOut: ImportLeftOut(.concealed, 1)), height: 180)
    }
}
