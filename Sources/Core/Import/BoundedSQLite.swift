// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation
import SQLite3

/// Opens a copy of another app's library for reading. The file may be damaged or made to do harm, so nothing in its
/// schema is trusted, its pages are checked, and the work SQLite does for it is counted: a small file can describe a
/// join that would run for hours and fill the disk.
enum BoundedSQLite {
    /// About ten times what the largest library Pesto takes needs, and a few seconds on any Mac.
    static let maxInstructions = 500_000_000
    private static let instructionsPerCheck = 100_000

    enum Failure: Error {
        case cannotOpen
    }

    static func withDatabase<Result>(
        at url: URL, maxInstructions: Int = maxInstructions, _ body: (OpaquePointer) throws -> Result
    ) throws
    -> Result {
        var handle: OpaquePointer?
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db = handle else {
            sqlite3_close(handle)
            throw Failure.cannotOpen
        }
        let checksLeft = UnsafeMutablePointer<Int>.allocate(capacity: 1)
        checksLeft.initialize(to: maxInstructions / instructionsPerCheck)
        defer {
            sqlite3_close(db)
            checksLeft.deallocate()
        }
        sqlite3_progress_handler(db, Int32(instructionsPerCheck), { context in
            guard let checksLeft = context?.assumingMemoryBound(to: Int.self) else { return 1 }
            checksLeft.pointee -= 1
            return checksLeft.pointee < 0 || Task.isCancelled ? 1 : 0
        }, checksLeft)
        sqlite3_exec(db, "PRAGMA trusted_schema = OFF; PRAGMA cell_size_check = ON", nil, nil, nil)
        return try body(db)
    }
}
#endif
