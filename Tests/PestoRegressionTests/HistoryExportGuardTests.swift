// SPDX-License-Identifier: MIT
import Foundation
import Testing

@Suite("Protection of macOS history export")
struct HistoryExportGuardTests {
    @Test("Select the destination before authorizing, then recheck locks before writing plaintext")
    func whenSavePanelCloses_thenExportStillNeedsAuthorization() throws {
        let exports = try SourceTree.swiftFiles(in: "Features/Settings", minimum: 20)
        let file = try #require(exports.first { $0.lastPathComponent == "DataSettings.swift" })
        let source = try String(contentsOf: file, encoding: .utf8)
        let start = try #require(source.range(of: "private func exportHistory()")).upperBound
        let end = try #require(source.range(of: "private func importHistory()", range: start..<source.endIndex))
            .lowerBound
        let body = source[start..<end]
        let destination = try #require(body.range(of: "chooseJSONExportDestination()"))
        let authorization = try #require(body.range(of: "ProtectedAction.permitted("))
        let export = try #require(body.range(of: ".export(lockedCollections:"))
        let write = try #require(body.range(of: "save(data, to:"))
        #expect(destination.upperBound < authorization.lowerBound)
        #expect(authorization.upperBound < export.lowerBound)
        try #require(export.upperBound < write.lowerBound)
        let checks = body[export.upperBound..<write.lowerBound]
        #expect(checks.contains("!appState.isHistoryLockedNow()"))
        #expect(checks.contains("LockedCollections.current() == lockedCollections"))
    }
}
