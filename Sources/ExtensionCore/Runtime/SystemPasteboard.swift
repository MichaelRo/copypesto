// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit

/// One `NSPasteboard`, serialized for cross-thread access.
///
/// `NSPasteboard` is not thread-safe: its internal type cache (`-[NSPasteboard _updateTypeCacheIfNeeded]`) throws
/// `NSRangeException` on macOS 27.3 when read concurrently with `clearContents()`/`setString(_:forType:)`. All reads
/// through `SystemPasteboard` and all Pesto writes through `AppPasteboard.withBoardLock` / `OwnWriteGate.write`
/// therefore serialize on `sharedBoardLock` (verified race-free under ThreadSanitizer on macOS 27.3).
public final class SystemPasteboard: PasteboardReading, @unchecked Sendable {
    /// Shared recursive lock serializing cross-thread reads (`SystemPasteboard`) and main-actor writes
    /// (`AppPasteboard.withBoardLock` / `OwnWriteGate.write`). Recursive so nested reads inside a write block cannot
    /// deadlock.
    public static let sharedBoardLock = NSRecursiveLock()

    private let board: NSPasteboard
    private let lock: NSRecursiveLock

    public init(_ board: NSPasteboard, lock: NSRecursiveLock = SystemPasteboard.sharedBoardLock) {
        self.board = board
        self.lock = lock
    }

    public func withBoardLock<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    public func withBoard<T>(_ body: (NSPasteboard) throws -> T) rethrows -> T {
        try withBoardLock { try body(board) }
    }

    public var changeCount: Int {
        withBoardLock { board.changeCount }
    }

    public func types() -> [NSPasteboard.PasteboardType] {
        withBoardLock { board.types ?? [] }
    }

    public func data(forType type: NSPasteboard.PasteboardType) -> Data? {
        withBoardLock {
            autoreleasepool { board.data(forType: type) }
        }
    }

    public func boundedData(forType type: NSPasteboard.PasteboardType, maxBytes: Int) -> BoundedPasteboardData {
        withBoardLock {
            autoreleasepool {
                guard let raw = board.data(forType: type), !raw.isEmpty else { return .missing }
                if raw.count > maxBytes {
                    return .tooLarge(byteCount: raw.count)
                }
                return .data(raw)
            }
        }
    }

    public func string(forType type: NSPasteboard.PasteboardType) -> String? {
        withBoardLock {
            autoreleasepool { board.string(forType: type) }
        }
    }

    public func fileURLs() -> [URL] {
        withBoardLock {
            autoreleasepool {
                let urls = board.readObjects(
                    forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
                ) as? [URL]
                return urls ?? []
            }
        }
    }

    @available(macOS 15.4, *)
    public var accessBehavior: NSPasteboard.AccessBehavior {
        withBoardLock { board.accessBehavior }
    }
}
#endif
