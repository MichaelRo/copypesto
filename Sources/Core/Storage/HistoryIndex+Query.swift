// SPDX-License-Identifier: MIT
import Foundation

extension HistoryIndex {
    private struct TagCheck {
        let prefixUTF8: [UInt8]
        let languageMask: [Bool]
    }

    /// The ids of the clips that pass `criteria`, in the history's order. A smart collection is the caller's rule,
    /// because it reads the clip itself; it replaces the plain collection check.
    public func matching(_ criteria: HistoryCriteria, smartCollection: ((UUID) -> Bool)? = nil) -> [UUID] {
        let rowSmart: ((HistoryRow) -> Bool)? = smartCollection.map { check in { check($0.id) } }
        return matching(criteria, smartRowPredicate: rowSmart)
    }

    func matching(_ criteria: HistoryCriteria, smartRowPredicate: ((HistoryRow) -> Bool)?) -> [UUID] {
        let query = CompiledQuery(criteria: criteria, index: self, hasSmartCollection: smartRowPredicate != nil)
        if !hasSearchText, !query.textIsEmpty { return [] }
        if query.cannotMatch { return [] }

        let isPlainCollection = criteria.collectionID != nil && smartRowPredicate == nil
        return haystackArena.withUnsafeBytes { arenaBuf in
            query.needle.withUnsafeBytes { needleBuf in
                rows.withUnsafeBufferPointer { rowBuf in
                    if isPlainCollection {
                        return matchPlainCollection(
                            rows: rowBuf, arena: arenaBuf, needle: needleBuf, query: query
                        )
                    }
                    return matchLinear(
                        rows: rowBuf, arena: arenaBuf, needle: needleBuf, query: query,
                        smartRowPredicate: smartRowPredicate
                    )
                }
            }
        }
    }

    private func matchLinear(
        rows: UnsafeBufferPointer<HistoryRow>,
        arena: UnsafeRawBufferPointer,
        needle: UnsafeRawBufferPointer,
        query: CompiledQuery,
        smartRowPredicate: ((HistoryRow) -> Bool)?
    )
    -> [UUID] {
        var result: [UUID] = []
        result.reserveCapacity(query.textIsEmpty && !query.hasScopeFilters ? rows.count : min(rows.count, 256))
        let arenaBase = arena.baseAddress
        let needleBase = needle.baseAddress
        let needleCount = needle.count
        let firstByte = needleCount == 1 ? Int32(query.needle[0]) : 0

        for i in 0..<rows.count {
            let row = rows[i]
            if query.hasScopeFilters, !query.matchesScope(row, smartRowPredicate: smartRowPredicate) { continue }
            if query.hasChipFilters, !query.matchesChips(row) { continue }
            if query.hasTokenFilters, !query.matchesTokens(row) { continue }
            if needleCount > 0 {
                let len = Int(row.arenaLength)
                let offset = Int(row.arenaOffset)
                guard len >= needleCount, offset >= 0, offset + len <= arena.count, let base = arenaBase else {
                    continue
                }
                let ptr = base.advanced(by: offset)
                if needleCount == 1 {
                    if memchr(ptr, firstByte, len) == nil { continue }
                } else if memmem(ptr, len, needleBase, needleCount) == nil {
                    continue
                }
            }
            result.append(row.id)
        }
        return result
    }

    private func matchPlainCollection(
        rows: UnsafeBufferPointer<HistoryRow>,
        arena: UnsafeRawBufferPointer,
        needle: UnsafeRawBufferPointer,
        query: CompiledQuery
    )
    -> [UUID] {
        var matched: [CollectionOrder.SortKey] = []
        matched.reserveCapacity(min(rows.count, 128))
        let arenaBase = arena.baseAddress
        let needleBase = needle.baseAddress
        let needleCount = needle.count
        let firstByte = needleCount == 1 ? Int32(query.needle[0]) : 0

        for i in 0..<rows.count {
            let row = rows[i]
            if query.hasScopeFilters, !query.matchesScope(row, smartRowPredicate: nil) { continue }
            if query.hasChipFilters, !query.matchesChips(row) { continue }
            if query.hasTokenFilters, !query.matchesTokens(row) { continue }
            if needleCount > 0 {
                let len = Int(row.arenaLength)
                let offset = Int(row.arenaOffset)
                guard len >= needleCount, offset >= 0, offset + len <= arena.count, let base = arenaBase else {
                    continue
                }
                let ptr = base.advanced(by: offset)
                if needleCount == 1 {
                    if memchr(ptr, firstByte, len) == nil { continue }
                } else if memmem(ptr, len, needleBase, needleCount) == nil {
                    continue
                }
            }
            matched.append(
                CollectionOrder.SortKey(id: row.id, order: row.collectionOrder, copiedAt: row.copiedAt)
            )
        }
        matched.sort(by: CollectionOrder.isOrderedBefore)
        return matched.map(\.id)
    }

    /// Precompiled, loop-invariant query state: resolves string sets (app bundle IDs, `from:` filters, `@lang` tokens,
    /// and type chips) into flat bitmasks and lookup tables once per keystroke instead of 5,000 times.
    private struct CompiledQuery {
        let criteria: HistoryCriteria
        let textIsEmpty: Bool
        let hasScopeFilters: Bool
        let hasChipFilters: Bool
        let hasTokenFilters: Bool
        let cannotMatch: Bool

        let scopeScopeID: UUID?
        let allowedScopeApps: [Bool]?
        let chipTypeMask: UInt8

        let parsed: ParsedSearchQuery
        let tokenTypeMask: UInt8
        let tokenDateCutoff: Date?
        let tokenDateBefore: Date?
        let allowedTokenApps: [Bool]?
        let tagChecks: [TagCheck]
        let needle: [UInt8]

        init(criteria: HistoryCriteria, index: HistoryIndex, hasSmartCollection: Bool) {
            self.criteria = criteria
            let parsed = SearchTokenParser.parse(criteria.query)
            self.parsed = parsed
            textIsEmpty = parsed.isEmpty
            hasTokenFilters = parsed.hasStructuredFilters
            scopeScopeID = hasSmartCollection ? nil : criteria.collectionID

            let apps = criteria.searchActive ? criteria.appBundleIDs.union(criteria.sources) : criteria.appBundleIDs
            let (scopeApps, scopeImpossible) = Self.buildScopeApps(apps, index: index)
            allowedScopeApps = scopeApps

            hasScopeFilters = criteria.now != nil || criteria.hidesSensitive || criteria.pinnedOnly
                || scopeApps != nil || criteria.collectionLock != .none
                || hasSmartCollection || criteria.collectionID != nil

            let chipMask = criteria.searchActive ? Self.typeMask(for: criteria.types) : 0
            chipTypeMask = chipMask
            let chipImpossible = criteria.searchActive && !criteria.types.isEmpty && chipMask == 0
            hasChipFilters = criteria.searchActive && (
                !criteria.types.isEmpty || criteria.dateCutoff != nil || criteria.dateBefore != nil
                    || criteria.sensitiveOnly || criteria.remoteOnly
            )

            tokenTypeMask = Self.typeMask(for: parsed.types.map(\.rawValue))
            (tokenDateCutoff, tokenDateBefore) = Self.tokenDateWindow(parsed.dateFilter, now: criteria.now ?? Date())
            let (tokenApps, tokenAppsImpossible) = Self.buildTokenApps(parsed.appFilters, index: index)
            allowedTokenApps = tokenApps
            tagChecks = Self.buildTagChecks(parsed.tagPrefixes, index: index)

            let foldedNeedle = parsed.text.isEmpty ? [] : Array(SearchMatching.fold(parsed.text).utf8)
            needle = foldedNeedle
            cannotMatch = scopeImpossible || chipImpossible || tokenAppsImpossible
                || foldedNeedle.contains(HistoryRow.separator)
        }

        private static func typeMask(for rawValues: some Sequence<String>) -> UInt8 {
            var mask: UInt8 = 0
            for raw in rawValues {
                mask |= HistoryRow.typeBit(for: raw)
            }
            return mask
        }

        private static func buildScopeApps(_ apps: Set<String>, index: HistoryIndex) -> ([Bool]?, Bool) {
            guard !apps.isEmpty else { return (nil, false) }
            var table = [Bool](repeating: false, count: index.bundleIDs.count)
            var any = false
            for bundle in apps {
                if let idx = index.bundleIDToIndex[bundle] {
                    table[Int(idx)] = true
                    any = true
                }
            }
            return (table, !any)
        }

        private static func buildTokenApps(_ filters: [String], index: HistoryIndex) -> ([Bool]?, Bool) {
            guard !filters.isEmpty else { return (nil, false) }
            var table = [Bool](repeating: false, count: index.bundleIDsLowercased.count)
            var any = false
            for i in 1..<index.bundleIDsLowercased.count {
                let bundle = index.bundleIDsLowercased[i]
                if filters.allSatisfy({ bundle.contains($0) }) {
                    table[i] = true
                    any = true
                }
            }
            return (table, !any)
        }

        private static func tokenDateWindow(_ filter: SearchDateFilter, now: Date) -> (Date?, Date?) {
            guard filter != .all else { return (nil, nil) }
            let window = ShelfFilter(
                hidesSensitive: false, searchActive: true, types: [], sources: [],
                date: filter, sensitiveOnly: false, now: now
            )
            return (window.dateCutoff, window.dateBefore)
        }

        private static func buildTagChecks(_ prefixes: [String], index: HistoryIndex) -> [TagCheck] {
            prefixes.map { prefix in
                let exactIdx = index.languageToIndex[prefix]
                let isExactLang = exactIdx.map { index.languageCounts[Int($0)] > 0 } ?? false
                var langMask = [Bool](repeating: false, count: index.languages.count)
                if !prefix.isEmpty {
                    if isExactLang, let exactIdx {
                        langMask[Int(exactIdx)] = true
                    } else {
                        for i in 1..<index.languages.count where index.languages[i].hasPrefix(prefix) {
                            langMask[i] = true
                        }
                    }
                }
                return TagCheck(prefixUTF8: Array(prefix.utf8), languageMask: langMask)
            }
        }

        @inline(__always)
        func matchesScope(_ row: HistoryRow, smartRowPredicate: ((HistoryRow) -> Bool)?) -> Bool {
            if let now = criteria.now, !row.isPinned, let expiry = row.expiresAt, expiry != .distantPast,
               expiry <= now
            {
                return false
            }
            if criteria.hidesSensitive, row.isNSFW { return false }
            if criteria.pinnedOnly, !row.isPinned || row.isTemplate { return false }
            if let allowed = allowedScopeApps, !allowed[Int(row.bundleIDIndex)] { return false }
            if !criteria.collectionLock.admits(collectionID: row.collectionID, in: scopeScopeID) { return false }
            if let smartRowPredicate { return smartRowPredicate(row) }
            if let collection = criteria.collectionID { return row.collectionID == collection }
            return true
        }

        @inline(__always)
        func matchesChips(_ row: HistoryRow) -> Bool {
            if chipTypeMask != 0, (row.typeBit & chipTypeMask) == 0 { return false }
            if let cutoff = criteria.dateCutoff, row.timestamp < cutoff { return false }
            if let before = criteria.dateBefore, row.timestamp >= before { return false }
            if criteria.sensitiveOnly, !row.isNSFW, !row.isSecret { return false }
            if criteria.remoteOnly, !row.isRemote { return false }
            return true
        }

        func matchesTokens(_ row: HistoryRow) -> Bool {
            if parsed.sensitiveOnly, !row.isSecret, !row.isNSFW { return false }
            if parsed.nsfwOnly, !row.isNSFW { return false }
            if parsed.pinnedOnly, !row.isPinned { return false }
            if parsed.snippetsOnly, !row.isTemplate,
               !row.tagsLowercased.contains(where: { $0.hasPrefix("snippet") })
            { return false }
            if parsed.remoteOnly, !row.isRemote { return false }
            if tokenTypeMask != 0, (row.typeBit & tokenTypeMask) == 0 { return false }
            if parsed.anyMark, row.mark == nil { return false }
            if !parsed.marks.isEmpty, !(row.mark.map(parsed.marks.contains) ?? false) { return false }
            if let cutoff = tokenDateCutoff, row.timestamp < cutoff { return false }
            if let before = tokenDateBefore, row.timestamp >= before { return false }
            if let allowed = allowedTokenApps, !allowed[Int(row.bundleIDIndex)] { return false }
            for check in tagChecks where !matchesTagOrLanguage(row, check) {
                return false
            }
            return true
        }

        private func matchesTagOrLanguage(_ row: HistoryRow, _ check: TagCheck) -> Bool {
            if check.languageMask[Int(row.languageIndex)] { return true }
            if row.tagsLowercased.isEmpty { return false }
            let prefix = check.prefixUTF8
            return row.tagsLowercased.contains { $0.utf8.starts(with: prefix) }
        }
    }
}
