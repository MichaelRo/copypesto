// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

public extension StorageService {
    /// Re-embeds all text/code items that lack an embedding. Returns the count of newly indexed items.
    func rebuildSemanticIndex() async throws -> Int {
        let textRaw = ClipboardType.text.rawValue
        let codeRaw = ClipboardType.code.rawValue
        let descriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate {
                ($0.typeRaw == textRaw || $0.typeRaw == codeRaw) && $0.sensitivityRaw == nil
            }
        )
        let all = try modelContext.fetch(descriptor)
        let candidates = all.filter { $0.embeddingData == nil && $0.displayPreviewText.count > 8 }
        var indexed = 0
        for item in candidates {
            guard let data = await embedder.embed(text: item.displayPreviewText) else { continue }
            item.embeddingData = data
            indexed += 1
        }
        if indexed > 0 { try saveOrRollback() }
        return indexed
    }

    /// Re-runs `ContentClassifier` over existing text/code items so improvements to the
    /// classifier (e.g. fewer prose-as-code false positives) apply retroactively. Only swaps
    /// between `.text` and `.code` and refreshes `detectedLanguage`; never reclassifies into
    /// url/color/image so card rendering isn't disturbed. Returns the number of items changed.
    func reclassifyContentTypes() async throws -> Int {
        let textRaw = ClipboardType.text.rawValue
        let codeRaw = ClipboardType.code.rawValue
        let descriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.typeRaw == textRaw || $0.typeRaw == codeRaw }
        )
        var changed = 0
        try await forEachClip(matching: descriptor) { item in
            guard let blob = item.blob,
                  let data = blob.decryptedData(),
                  let text = String(data: data, encoding: .utf8) else { return }
            let result = ContentClassifier.classify(text: text)
            let newType: ClipboardType = (result.type == .code) ? .code : .text
            let newLang: String? = (result.type == .code || result.type == .text) ? result.detectedLanguage : nil
            if item.typeRaw != newType.rawValue || item.detectedLanguage != newLang {
                item.typeRaw = newType.rawValue
                item.detectedLanguage = newLang
                changed += 1
            }
        }
        return changed
    }

    /// Re-screens existing image and link items. Called when the user switches the sensitive filter mode so
    /// previously captured clips get flagged retroactively. Only ever sets `isNSFW = true`. Returns the total count
    /// of sensitive clips in history after the scan.
    func rescanNSFWImages() async throws -> Int {
        let imageRaw = ClipboardType.image.rawValue
        let urlRaw = ClipboardType.url.rawValue
        let descriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { ($0.typeRaw == imageRaw || $0.typeRaw == urlRaw) && $0.isNSFW == false }
        )
        let idContext = ModelContext(modelContainer)
        let ids = try idContext.fetchIdentifiers(descriptor)
        let learned = learnedRules.applied()
        let pageSize = 20
        for start in stride(from: 0, to: ids.count, by: pageSize) {
            try Task.checkCancellation()
            let page = Array(ids[start..<min(start + pageSize, ids.count)])
            let candidates = try loadNSFWCandidates(for: page, imageRaw: imageRaw)
            var flaggedIDs: [UUID] = []
            for candidate in candidates {
                try Task.checkCancellation()
                if candidate.isImage {
                    if NSFWURLDetector.keywordScore(in: candidate.text) >= 0.85 {
                        flaggedIDs.append(candidate.id)
                    } else if let data = candidate.blobData, await imageScreener.isSensitive(imageData: data) {
                        flaggedIDs.append(candidate.id)
                    }
                } else if LearnedSensitivityJudge.isExplicitLink(candidate.text, rules: learned) {
                    flaggedIDs.append(candidate.id)
                }
            }
            if !flaggedIDs.isEmpty {
                try StoreMutationGate.withWriteLock(for: modelContainer) {
                    let writeContext = ModelContext(modelContainer)
                    let surviving = try writeContext.fetch(FetchDescriptor<ClipboardItem>(
                        predicate: #Predicate { flaggedIDs.contains($0.id) }
                    ))
                    for item in surviving {
                        item.isNSFW = true
                    }
                    if !surviving.isEmpty { try writeContext.saveOrRollback() }
                }
            }
            await Task.yield()
        }
        let countContext = ModelContext(modelContainer)
        let totalDescriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.isNSFW == true })
        return try countContext.fetchCount(totalDescriptor)
    }

    private func loadNSFWCandidates(for page: [PersistentIdentifier], imageRaw: String) throws -> [NSFWCandidate] {
        try StoreMutationGate.withReadLock(for: modelContainer) {
            let pageContext = ModelContext(modelContainer)
            let items = try pageContext.fetch(FetchDescriptor<ClipboardItem>(
                predicate: #Predicate { page.contains($0.persistentModelID) }
            ))
            return items.map { item in
                if item.typeRaw == imageRaw {
                    let text = recognizedTexts.load(for: item.id) ?? item.displayPreviewText
                    let data = NSFWURLDetector.keywordScore(in: text) >= 0.85 ? nil : item.blob?.decryptedData()
                    return NSFWCandidate(id: item.id, isImage: true, text: text, blobData: data)
                }
                let urlText = item.blob?.decryptedText() ?? item.displayPreviewText
                return NSFWCandidate(id: item.id, isImage: false, text: urlText, blobData: nil)
            }
        }
    }
}

private struct NSFWCandidate {
    let id: UUID
    let isImage: Bool
    let text: String
    let blobData: Data?
}
