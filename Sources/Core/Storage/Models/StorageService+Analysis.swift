// SPDX-License-Identifier: MIT
import Foundation
import os
import SwiftData

/// What judging a copy needs, held apart from the clip so the judging can happen after the clip is saved.
struct IngestAnalysisInput {
    let clipType: ClipboardType
    /// The picture's bytes, for reading its text and asking the model about it.
    let image: Data?
    /// The text after the ingest rules (for a picture, empty), which is scanned for secrets.
    let text: String
    /// The address, for the link check.
    let link: String?
    /// Where the media/image came from (e.g. from an HTML <img> tag or source address).
    let sourceURL: URL?
    let readsImages: Bool
    let screensContent: Bool
    var needsPerceptualHash = false
    var knownNSFW: Bool?
    /// The clip's stored, keyed hash and what the person taught (ADR 0003), read once per copy.
    var contentHash: String?
    var learned = LearnedSensitivityRules.empty

    /// Text larger than this is scanned after it is saved: the scan took 430 ms for 5 MB.
    static let backgroundTextBytes = 100_000

    /// Pictures are read and shown to the model; both take hundreds of milliseconds, so the card appears first.
    var runsInTheBackground: Bool {
        switch clipType {
        case .image: readsImages || screensContent || needsPerceptualHash
        case .text, .code: text.utf8.count > Self.backgroundTextBytes
        default: false
        }
    }
}

/// What the judging found.
struct IngestAnalysis {
    /// The first `CardPreviewText.previewLength` characters of the picture's text: its preview.
    var ocrText: String?
    /// The whole text, up to `RecognizedText.maxBytes` (ADR 0002). Kept in a file only when it is longer than the
    /// preview and nothing in it is a secret.
    var recognizedText: String?
    var isNSFW = false
    var sensitivity: SensitiveContentDetector.Result?
    var perceptualHash: String?
    /// Bounded PNG produced once during OCR so barcode detection reuses it without a second XPC re-encode.
    var predecodedBoundedPNG: Data?
    /// Barcodes decoded during ingest analysis so `otpauth://` QR secrets are masked before `analysisPending` clears
    /// and the menu cache is warmed without running Vision twice.
    var barcodes: [BarcodePayload]?
}

extension StorageService {
    static let analysisSlots = 2
    static let analysisLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "IngestAnalysis")

    /// Reads a picture's text, asks the model about it, checks a link, and scans text for secrets. Pure of the store,
    /// so
    /// it runs off this actor while the clip is already on the shelf.
    nonisolated static func analyze(
        _ input: IngestAnalysisInput,
        recognizer: any TextRecognizing,
        screener: any ImageSensitivityScreening,
        precomputedNSFW: Bool? = nil
    ) async
    -> IngestAnalysis {
        var analysis = IngestAnalysis()
        if input.clipType == .image, let image = input.image {
            if let precomputedNSFW {
                analysis.isNSFW = precomputedNSFW
            } else if input.screensContent {
                if let source = input.sourceURL,
                   LearnedSensitivityJudge.isExplicitLink(source.absoluteString, rules: input.learned)
                {
                    analysis.isNSFW = true
                } else {
                    analysis.isNSFW = await screener.isSensitive(imageData: image)
                }
            }
            if input.needsPerceptualHash {
                analysis.perceptualHash = PerceptualHasher.hash(imageData: image)
            }
            if input.readsImages {
                let read: String?
                if let ocr = recognizer as? OCRService,
                   !OCRService.isDisabled(environment: ProcessInfo.processInfo.environment),
                   let bounded = await MediaDecoding.current.boundedPNG(from: image, maxPixel: 0)
                {
                    analysis.predecodedBoundedPNG = bounded
                    read = await ocr.recognize(boundedPNG: bounded)
                } else {
                    read = await recognizer.recognize(imageData: image)
                }
                if let read {
                    let whole = RecognizedText.capped(read)
                    analysis.recognizedText = whole
                    analysis.ocrText = String(whole.prefix(CardPreviewText.previewLength))
                }
            }
            if !analysis.isNSFW, input.screensContent,
               let ocr = analysis.recognizedText, NSFWURLDetector.keywordScore(in: ocr) >= 0.85
            {
                analysis.isNSFW = true
            }
        } else if input.clipType == .url, input.screensContent, let link = input.link {
            analysis.isNSFW = LearnedSensitivityJudge.isExplicitLink(link, rules: input.learned)
        }
        let text = input.text
        // Text found inside a picture is content too: a screenshot of a terminal can hold an API key.
        let contentHash = input.contentHash
        let learned = input.learned
        analysis.sensitivity = if text.utf8.count > IngestAnalysisInput.backgroundTextBytes {
            await Task.detached(priority: .utility) {
                LearnedSensitivityJudge.secret(in: text, contentHash: contentHash, rules: learned)
            }.value
        } else {
            LearnedSensitivityJudge.secret(in: text, contentHash: contentHash, rules: learned)
        }
        // The whole text is scanned, not the preview: what is kept for Copy Recognized Text must hold no secret.
        if analysis.sensitivity == nil, let ocr = analysis.recognizedText {
            analysis.sensitivity = SensitiveContentDetector.detectAnywhere(in: ocr)
        }
        await scanImageBarcodesForSecrets(input: input, analysis: &analysis)
        return analysis
    }

    /// Scans barcodes before finishing analysis so 2FA/TOTP QR codes (`otpauth://`) are masked and blocked from sync
    /// before `analysisPending` clears, reusing the already-decoded bounded PNG without a second XPC pass.
    private nonisolated static func scanImageBarcodesForSecrets(
        input: IngestAnalysisInput, analysis: inout IngestAnalysis
    ) async {
        guard input.clipType == .image,
              analysis.sensitivity == nil,
              RuntimeConfiguration.current.mode != .uiTest,
              let image = input.image else { return }
        let barcodes: [BarcodePayload] = if let bounded = analysis.predecodedBoundedPNG {
            await BarcodeDetector.detectInBoundedPNG(bounded)
        } else {
            await BarcodeDetector.detect(in: image)
        }
        analysis.barcodes = barcodes
        if barcodes.contains(where: \.isOTPAuth) {
            analysis.sensitivity = SensitiveContentDetector.Result(
                category: .oauthToken,
                maskedPreview: SensitiveContentDetector.dotsOnlyMask
            )
        }
    }

    /// A UI-test launch skips text recognition (it is slow and judges nothing), except for the film's seed, whose
    /// boarding pass must be findable by the words inside it, and a launch that asks (`readsPictureText`).
    public nonisolated static func readsImages(in configuration: RuntimeConfiguration) -> Bool {
        configuration.mode != .uiTest || configuration.seed == .lunchRush || configuration.seed == .secretPicture
            || configuration.readsPictureText
    }

    func input(
        for clipType: ClipboardType, image: Data?, text: String, link: String?, sourceURL: URL? = nil,
        needsPerceptualHash: Bool = false, knownNSFW: Bool? = nil, contentHash: String? = nil
    )
    -> IngestAnalysisInput {
        IngestAnalysisInput(
            clipType: clipType, image: image, text: text, link: link, sourceURL: sourceURL,
            readsImages: Self.readsImages(in: RuntimeConfiguration.current),
            screensContent: knownNSFW == nil && nsfwModeProvider().detectsContent,
            needsPerceptualHash: needsPerceptualHash && MediaDecoding.current.decodesInProcess,
            knownNSFW: knownNSFW,
            contentHash: contentHash,
            learned: learnedRules.applied()
        )
    }

    /// Judges a clip that was saved without being judged, then fills in what was found. Tracked, so
    /// `waitForBackgroundWork()` and a test can wait for it. `gifSource` is the address of a browser's GIF for this
    /// still picture: it is fetched once the picture's content-filter verdict is in, never before (ADR 0006).
    func startAnalysis(of itemID: UUID, input: IngestAnalysisInput, gifSource: URL? = nil) {
        let recognizer = textRecognizer
        let screener = imageScreener
        let taskID = UUID()
        let task = Task.detached(priority: .utility) { [self] in
            var precomputedNSFW: Bool? = input.knownNSFW
            if precomputedNSFW == nil, input.clipType == .image, input.screensContent, let imageData = input.image {
                let explicitSource = input.sourceURL
                    .map { LearnedSensitivityJudge.isExplicitLink($0.absoluteString, rules: input.learned) } ?? false
                let sensitive = explicitSource ? true : await screener.isSensitive(imageData: imageData)
                precomputedNSFW = sensitive
                if !Task.isCancelled {
                    await finishNSFWCheck(of: itemID, isNSFW: sensitive)
                }
            }
            if let gifSource, !Task.isCancelled {
                await handleGIFSource(
                    gifSource,
                    for: itemID,
                    screensContent: input.screensContent,
                    isNSFW: precomputedNSFW
                )
            }
            await acquireAnalysisSlot()
            let barcodeToken = BarcodeDetector.currentGenerationToken(for: itemID)
            var completedAnalysis: IngestAnalysis?
            if !Task.isCancelled {
                let judging = PerfSignposts.copy.begin("analysis")
                let analysis = await Self.analyze(
                    input, recognizer: recognizer, screener: screener, precomputedNSFW: precomputedNSFW
                )
                completedAnalysis = analysis
                if !Task.isCancelled,
                   RuntimeConfiguration.current.mode != .uiTest,
                   gifSource == nil,
                   input.clipType == .image,
                   analysis.sensitivity == nil,
                   !analysis.isNSFW,
                   let imageData = input.image,
                   await mayPrewarmThumbnail(for: itemID, expectedContentHash: input.contentHash)
                {
                    await ThumbnailService.prewarm(id: itemID, imageData: imageData, maxPixel: 480)
                }
                if !Task.isCancelled {
                    await saveVerdict(of: itemID, input: input, analysis: analysis)
                }
                judging.end()
            }
            await releaseAnalysisSlot()
            if await mayCacheDerivedMetadata(for: itemID) {
                await Self.detectBarcodesIfEligible(
                    itemID: itemID, input: input, analysis: completedAnalysis, barcodeToken: barcodeToken
                )
            }
            await endAnalysis(taskID, for: itemID)
        }
        trackBackgroundTask(taskID, for: itemID, in: &pendingAnalyses, task: task)
    }

    private nonisolated static func detectBarcodesIfEligible(
        itemID: UUID,
        input: IngestAnalysisInput,
        analysis: IngestAnalysis?,
        barcodeToken: InvalidationGenerations.Token
    ) async {
        guard !Task.isCancelled, RuntimeConfiguration.current.mode != .uiTest,
              input.clipType == .image, let analysis, analysis.sensitivity == nil, !analysis.isNSFW,
              let imageData = input.image, let contentHash = input.contentHash else { return }
        if let precomputed = analysis.barcodes {
            BarcodeDetector.storeCached(
                precomputed, id: itemID, contentHash: contentHash, ifUnchangedSince: barcodeToken
            )
        } else if let boundedPNG = analysis.predecodedBoundedPNG {
            _ = await BarcodeDetector.detect(id: itemID, contentHash: contentHash, boundedPNG: boundedPNG)
        } else {
            _ = await BarcodeDetector.detect(id: itemID, contentHash: contentHash, imageData: { imageData })
        }
    }

    private func handleGIFSource(
        _ gifSource: URL, for itemID: UUID, screensContent: Bool, isNSFW: Bool?
    ) {
        if screensContent, isNSFW == true {
            storePendingGIFSource(gifSource, for: itemID)
        } else {
            startGIFUpgrade(of: itemID, from: gifSource, screens: screensContent)
        }
    }

    /// Two clips are judged at a time: restoring a backup of a thousand pictures must not start a thousand readings
    /// and a thousand model sessions at once.
    private func acquireAnalysisSlot() async {
        if runningAnalyses < Self.analysisSlots {
            runningAnalyses += 1
            return
        }
        await withCheckedContinuation { analysisQueue.append($0) }
    }

    private func releaseAnalysisSlot() {
        if analysisQueue.isEmpty {
            runningAnalyses -= 1
        } else {
            analysisQueue.removeFirst().resume()
        }
    }

    func endAnalysis(_ id: UUID, for itemID: UUID) {
        pendingAnalyses[id] = nil
        untrackBackgroundTask(id, for: itemID)
    }

    private func mayCacheDerivedMetadata(for itemID: UUID) -> Bool {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == itemID })
        descriptor.fetchLimit = 1
        guard let item = try? modelContext.fetch(descriptor).first else { return false }
        return item.sensitivityRaw == nil && !item.isNSFW && !item.isAlwaysCovered
    }

    private func mayPrewarmThumbnail(for itemID: UUID, expectedContentHash: String?) -> Bool {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == itemID })
        descriptor.fetchLimit = 1
        guard let item = try? modelContext.fetch(descriptor).first else { return false }
        guard item.blob?.mimeType != "com.compuserve.gif" else { return false }
        if let expectedContentHash, item.contentHash != expectedContentHash { return false }
        return item.sensitivityRaw == nil && !item.isNSFW && !item.isAlwaysCovered
    }

    /// A clip in a collection locked on this device (ADR 0003), or one covered by the content filter or the person's
    /// sensitivity choice (ADR 0003), stays out of the last-item file, which `pesto` and AppleScript read without
    /// asking.
    func keepsOutOfLastItemFile(_ item: ClipboardItem) -> Bool {
        item.isCoveredByContentFilter(in: NSFWMode.current())
            || ShortcutClipSearch.isInLockedCollection(item, locked: LockedCollections.current())
    }

    /// An app the person asked to cover (ADR 0003): flagged after admission, so it can never drop a copy. A clip that
    /// arrives with a verdict of its own (sync, a restore) is not a new copy from the app.
    func coverIfAppRuleApplies(
        to item: ClipboardItem, capture: PasteboardCapture, rules: LearnedSensitivityRules, knownNSFW: Bool?
    ) {
        guard knownNSFW == nil, !capture.isRemote,
              LearnedSensitivityJudge.coversApp(bundleID: capture.sourceBundleID, rules: rules) else { return }
        item.isNSFW = true
        item.updateMetadata { $0.alwaysCovered = true }
    }

    /// Stores the screener's flag as soon as it answers, so a flagged picture is blurred while its text is read. The
    /// picture stays pending: its verdict also holds the secret scan, which `finishAnalysis` ends (ADR 0003).
    func finishNSFWCheck(of itemID: UUID, isNSFW: Bool) {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == itemID })
        descriptor.fetchLimit = 1
        guard let item = try? modelContext.fetch(descriptor).first, item.analysisPending else { return }
        item.isNSFW = isNSFW || item.isAlwaysCovered
        try? saveOrRollback()
        if keepsOutOfLastItemFile(item) { lastItemStore.clear(ifItemID: item.id) }
    }

    /// A clip whose verdict was not saved stays covered, and nothing else judges it before the next launch: so a store
    /// that refuses once (a full disk, a busy file) is asked again.
    private func saveVerdict(of itemID: UUID, input: IngestAnalysisInput, analysis: IngestAnalysis) async {
        for delay in verdictSaving.retryDelays {
            if finishAnalysis(of: itemID, input: input, analysis: analysis) { return }
            do { try await Task.sleep(for: delay) } catch { return }
        }
        finishAnalysis(of: itemID, input: input, analysis: analysis)
    }

    /// Stores the verdict on the clip and uncovers it. A clip deleted meanwhile stays deleted. False when the store
    /// refused the save.
    @discardableResult
    func finishAnalysis(of itemID: UUID, input: IngestAnalysisInput, analysis: IngestAnalysis) -> Bool {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == itemID })
        descriptor.fetchLimit = 1
        guard let item = try? modelContext.fetch(descriptor).first,
              item.analysisPending || input.clipType == .image else { return true }
        // A copy a password manager marked concealed already carries its own hidden preview; the scan adds nothing to
        // it.
        if item.sensitivityRaw == nil {
            let sensitivity = analysis.sensitivity
            let preview = sensitivity?.maskedPreview ?? analysis.ocrText ?? String(input.text.prefix(500))
            do {
                let sealed = try storedPreview(
                    for: item.id, clipType: input.clipType, sensitivity: sensitivity, preview: preview
                )
                item.previewText = sealed.plain
                item.previewCiphertext = sealed.envelope?.ciphertext
                item.previewNonce = sealed.envelope?.nonce
                item.previewAADBound = sealed.envelope != nil
                if let sensitivity {
                    item.sensitivityRaw = sensitivity.category.rawValue
                    item.legacySensitivityMaskedPreview = sealed.envelope == nil ? sensitivity.maskedPreview : nil
                    ThumbnailService.invalidate(id: item.id)
                    BarcodeDetector.invalidate(id: item.id)
                }
            } catch {
                // A preview that cannot be sealed is not stored in the clear: the clip keeps no preview (ADR 0002).
                Self.analysisLogger
                    .error("Preview not sealed after analysis: \(error.localizedDescription, privacy: .public)")
                if let sensitivity {
                    item.sensitivityRaw = sensitivity.category.rawValue
                    item.legacySensitivityMaskedPreview = nil
                    ThumbnailService.invalidate(id: item.id)
                    BarcodeDetector.invalidate(id: item.id)
                }
            }
        }
        if item.perceptualHash == nil, let computedHash = analysis.perceptualHash {
            item.perceptualHash = computedHash
        }
        // A flag only adds: the browser's GIF, fetched after the first verdict, may have flagged the clip already. A
        // verdict that arrived with the clip (sync) was stored at ingest and is not set again here, so a later record
        // or the person uncovering it while this reading ran is not undone.
        if input.knownNSFW == nil {
            item.isNSFW = item.isNSFW || analysis.isNSFW
        }
        item.analysisPending = false
        // A clip from another device arrived judged, with the sender's stamp. Ending this device's reading of it is
        // not an edit: a stamp here would outrank whatever the sender changed meanwhile (last writer wins) and send the
        // stale clip back. Only a verdict that adds something a record carries (a secret, a cover) stamps.
        if item.syncOrigin != nil, item.syncFingerprint == item.syncFingerprintValue(analysisPending: true) {
            item.syncFingerprint = item.syncFingerprintValue()
        }
        do {
            try verdictSaving.beforeSave?()
            try saveOrRollback()
        } catch {
            modelContext.rollback()
            Self.analysisLogger.error("Analysis not saved: \(error.localizedDescription, privacy: .public)")
            return false
        }
        keepRecognizedText(analysis.recognizedText, for: item)
        mirrorToLastItemFile(item)
        startEmbedding(for: item, text: input.text)
        return true
    }

    /// The whole text of a picture is kept in its own sealed file when the preview cut it (ADR 0002), after the clip is
    /// saved, so a failed save leaves no file. A secret keeps none: only the mask is stored for it.
    private func keepRecognizedText(_ text: String?, for item: ClipboardItem) {
        guard item.type == .image, item.sensitivityRaw == nil, let text, RecognizedText.needsFile(text) else { return }
        do {
            try recognizedTexts.save(text, for: item.id)
        } catch {
            Self.analysisLogger
                .error("Recognized text not kept: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Clips left pending by an app that quit mid-judging are judged again, from their stored data.
    public func resumePendingAnalysis() async {
        let descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.analysisPending })
        guard let pending = try? modelContext.fetch(descriptor) else { return }
        for item in pending {
            guard let data = item.blob?.decryptedData() else {
                item.analysisPending = false
                continue
            }
            let isImage = item.type == .image
            let text = isImage ? "" : String(bytes: data, encoding: .utf8) ?? ""
            startAnalysis(
                of: item.id,
                input: input(
                    for: item.type, image: isImage ? data : nil, text: text, link: nil, contentHash: item.contentHash
                )
            )
        }
        try? saveOrRollback()
    }

    func finishIngest(
        item: ClipboardItem, payloadString: String, gifSource: URL?,
        judgedLater: Bool, analysisInput: IngestAnalysisInput
    ) {
        if let gifSource, !judgedLater {
            if analysisInput.screensContent, item.isNSFW {
                item.updateMetadata { $0.pendingGIFSourceURL = gifSource.absoluteString }
                try? saveOrRollback()
            } else {
                startGIFUpgrade(of: item.id, from: gifSource, screens: analysisInput.screensContent)
            }
        }
        if judgedLater {
            startAnalysis(of: item.id, input: analysisInput, gifSource: gifSource)
        } else {
            startEmbedding(for: item, text: payloadString)
            noteSignature(of: item, text: payloadString)
            mirrorToLastItemFile(item)
        }
    }
}
