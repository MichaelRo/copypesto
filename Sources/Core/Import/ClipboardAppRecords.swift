// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation

/// Gathers a library's clips while its reader goes through them, within what one import may hold in memory. The first
/// clip that does not fit closes the list, so a reader that goes from the clips that matter most (pinned, then newest)
/// keeps exactly those, and the rest are counted without being read.
struct ClipboardAppRecords {
    private(set) var records: [PasteImportRecord] = []
    private(set) var leftOut = ImportLeftOut()
    private(set) var isFull = false
    private var bytes = 0
    private let maxRecords: Int
    let maxBytes: Int

    init(
        maxRecords: Int = ClipboardAppLibraryReader.maxRecords,
        maxBytes: Int = ClipboardAppLibraryReader.maxPayloadBytes
    ) {
        self.maxRecords = maxRecords
        self.maxBytes = maxBytes
    }

    mutating func add(_ record: PasteImportRecord) {
        guard !record.representations.isEmpty else { return leaveOut(.unreadable) }
        let size = record.payloadBytes
        guard !isFull, records.count < maxRecords, bytes + size <= maxBytes else {
            isFull = true
            return leaveOut(.overBudget)
        }
        records.append(record)
        bytes += size
    }

    mutating func leaveOut(_ reason: ImportLeftOutReason, _ count: Int = 1) {
        leftOut.add(reason, count)
    }

    mutating func leaveOutOverBudget() {
        isFull = true
        leftOut.add(.overBudget, 1)
    }

    var remainingBytes: Int {
        max(0, maxBytes - bytes)
    }

    /// An empty list with what is left of this one's room, for a library whose clips are in two places.
    func withRoomLeft() -> ClipboardAppRecords {
        var next = ClipboardAppRecords(maxRecords: maxRecords - records.count, maxBytes: maxBytes - bytes)
        next.isFull = isFull
        return next
    }

    var library: ClipboardAppLibrary {
        ClipboardAppLibrary(records: records, leftOut: leftOut)
    }

    /// For a reader that went from the newest clip to the oldest: the clips from the oldest on, as they were copied.
    var libraryOldestFirst: ClipboardAppLibrary {
        ClipboardAppLibrary(
            records: records.reversed().sorted { $0.timestamp < $1.timestamp }, leftOut: leftOut
        )
    }
}

/// What a clip of another app is, before its content is read.
struct ClipboardAppItem {
    var pinboard: String?
    var title: String?
    var timestamp: Date
    var sourceBundleID: String?
}

/// One piece of a clip's content, or why there is none.
enum ClipboardAppContent {
    case representation(PasteImportRecord.Representation)
    case leftOut(ImportLeftOutReason)

    /// A marker says "private" by being there, whatever it holds, so it counts before its value is looked at.
    init(uti: String, _ payload: @autoclosure () -> ClipboardAppPayload) {
        guard !ExclusionRules.concealedTypeMarkers.contains(uti) else {
            self = .leftOut(.concealed)
            return
        }
        switch payload() {
        case let .data(data): self = .representation(.init(uti: uti, dataBase64: data.base64EncodedString()))
        case let .leftOut(reason): self = .leftOut(reason)
        }
    }

    var representation: PasteImportRecord.Representation? {
        if case let .representation(representation) = self { representation } else { nil }
    }

    static func text(_ text: String, uti: String = "public.utf8-plain-text") -> ClipboardAppContent {
        guard !text.isEmpty else { return .leftOut(.unreadable) }
        guard text.utf8.count <= ClipboardAppLibraryReader.maxValueBytes else { return .leftOut(.tooLarge) }
        return .representation(.init(uti: uti, dataBase64: Data(text.utf8).base64EncodedString()))
    }
}

/// The bytes of a column or a file, or why they cannot be used.
enum ClipboardAppPayload: Equatable {
    case data(Data)
    case leftOut(ImportLeftOutReason)

    var data: Data? {
        if case let .data(data) = self { data } else { nil }
    }
}
#endif
