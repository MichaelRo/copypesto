// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

public extension StorageService {
    /// Counts a paste of something made from this clip (an AI answer) as a use of the clip: it moves to the front of
    /// the history, as a paste of the clip itself does. Returns false when no such clip exists. A use is not an edit,
    /// so Undo does not hold it.
    @discardableResult
    func notePasted(id: UUID, at date: Date = .now) throws -> Bool {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let item = try modelContext.fetch(descriptor).first else { return false }
        item.notePasted(at: date)
        try saveOrRollback()
        return true
    }

    /// Moves a batch of clips to the front of history in selection order (`ids[0]` newest at `baseDate`, each next clip
    /// 1 ms earlier), recording a paste when `countPaste` is true or a copy otherwise.
    func noteUsedBatch(ids: [UUID], countPaste: Bool, baseDate: Date = .now) throws {
        guard !ids.isEmpty else { return }
        let unique = Set(ids)
        let descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { unique.contains($0.id) })
        let byID = try Dictionary(
            modelContext.fetch(descriptor).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var changed = false
        for (index, id) in ids.enumerated() {
            guard let item = byID[id] else { continue }
            let stamped = baseDate.addingTimeInterval(-0.001 * Double(index))
            if countPaste {
                item.notePasted(at: stamped)
            } else {
                item.bringToFront(at: stamped)
            }
            changed = true
        }
        if changed {
            try saveOrRollback()
        }
    }
}
