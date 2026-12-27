// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation
import SQLite3
@testable import PestoCore

/// A library of another clipboard app, made from SQL in a folder of its own that goes with it.
final class LibraryFixtureDatabase {
    let directory: URL
    let url: URL

    init(_ statements: String, named name: String = "Library.sqlite") throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("library-fixture-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent(name)
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open(url.path, &db) == SQLITE_OK,
              sqlite3_exec(db, statements, nil, nil, nil) == SQLITE_OK else
        {
            throw ClipboardAppLibraryReader.ReadError.unreadable
        }
    }

    @discardableResult
    func createExternalFile(subpath: String, data: Data) throws -> URL {
        let target = directory.appendingPathComponent(subpath)
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try data.write(to: target)
        return target
    }

    deinit { try? FileManager.default.removeItem(at: directory) }
}

func hex(_ text: String) -> String {
    hex(Data(text.utf8))
}

func hex(_ data: Data) -> String {
    let digits = Array("0123456789abcdef".utf8)
    return String(bytes: data.flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 15)]] }, encoding: .utf8) ?? ""
}
#endif
