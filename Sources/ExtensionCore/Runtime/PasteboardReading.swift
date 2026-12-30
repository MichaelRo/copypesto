// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit

/// Outcome of reading a pasteboard representation with an upper byte bound, letting the concrete pasteboard
/// discard oversized payloads inside an `autoreleasepool` before bridging them across actors.
public enum BoundedPasteboardData: Sendable {
    case data(Data)
    case tooLarge(byteCount: Int)
    case missing
}

/// Minimal pasteboard protocol so we can drive the watcher from tests.
public protocol PasteboardReading: ChangeCounting, Sendable {
    var changeCount: Int { get }
    func types() -> [NSPasteboard.PasteboardType]
    func data(forType type: NSPasteboard.PasteboardType) -> Data?
    func boundedData(forType type: NSPasteboard.PasteboardType, maxBytes: Int) -> BoundedPasteboardData
    func string(forType type: NSPasteboard.PasteboardType) -> String?
    /// Every file on the board. A Finder copy of several files has one pasteboard item per file, and
    /// `data(forType:)` only reads the first.
    func fileURLs() -> [URL]
}

public extension PasteboardReading {
    func boundedData(forType type: NSPasteboard.PasteboardType, maxBytes: Int) -> BoundedPasteboardData {
        guard let payload = data(forType: type), !payload.isEmpty else { return .missing }
        return payload.count > maxBytes ? .tooLarge(byteCount: payload.count) : .data(payload)
    }

    func fileURLs() -> [URL] {
        PasteboardFiles.single(from: self)
    }
}

public enum PasteboardFiles {
    public static func single(from board: some PasteboardReading) -> [URL] {
        guard let data = board.data(forType: .fileURL),
              let text = String(data: data, encoding: .utf8) else { return [] }
        return FileClip.urls(from: text)
    }
}

extension NSPasteboard: ChangeCounting {}
#endif
