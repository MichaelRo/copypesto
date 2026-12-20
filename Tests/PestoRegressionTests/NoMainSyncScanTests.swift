// SPDX-License-Identifier: MIT
import Foundation
import Testing

@Suite("No DispatchQueue.main.sync in Sources (PLT-009)")
struct NoMainSyncScanTests {
    @Test("no source file calls DispatchQueue.main.sync")
    func whenScanningSources_thenNoMainSyncExists() throws {
        let files = try SourceTree.allSwiftFiles(in: SourceTree.minimumFileCounts)
        var offenders: [String] = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            if text.contains("DispatchQueue.main.sync") {
                offenders.append(file.lastPathComponent)
            }
        }
        #expect(offenders.isEmpty, "DispatchQueue.main.sync found in: \(offenders)")
    }
}
