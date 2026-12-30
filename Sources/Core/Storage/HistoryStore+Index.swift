// SPDX-License-Identifier: MIT
import Foundation
import Synchronization

// MARK: - Building the index

extension HistoryStore {
    func startIndexBuild() {
        buildTask?.cancel()
        index = nil
        build = IndexBuild(remaining: items[...])
        buildTask = Task { [weak self] in
            while let self, self.build != nil, !Task.isCancelled {
                self.buildSlice(Self.indexSlice)
                try? await Task.sleep(for: .milliseconds(4))
            }
        }
    }

    func buildSlice(_ count: Int) {
        guard var current = build else { return }
        build = nil
        let slice = current.remaining.prefix(count)
        current.rows.append(contentsOf: slice.map { HistoryRow($0) })
        current.remaining = current.remaining.dropFirst(slice.count)
        if current.remaining.isEmpty { index = HistoryIndex(rows: current.rows) } else { build = current }
    }

    func finishBuild() {
        buildTask?.cancel()
        while build != nil {
            buildSlice(Self.indexSlice)
        }
    }
}

final class SavesInFlight: Sendable {
    private let value = Mutex(0)
    var isPending: Bool {
        value.withLock { $0 > 0 }
    }

    func add(_ delta: Int) {
        value.withLock { $0 += delta }
    }
}
