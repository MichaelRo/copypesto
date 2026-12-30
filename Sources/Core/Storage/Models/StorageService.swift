// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import ImageIO
import SwiftData

/// Ingest pipeline: PasteboardCapture → dedupe → sensitivity → source app → encrypt → SwiftData.
///
/// Runs as a ModelActor so all SwiftData writes happen on the dedicated model executor.
/// The injected `clock` parameter lets tests control the dedup window.
public actor StorageService: ModelActor {
    public nonisolated let modelExecutor: any ModelExecutor
    public nonisolated let modelContainer: ModelContainer

    /// Not `@ModelActor`: the macro's initializer takes only the container, and what the service depends on arrives in
    /// `environment` (W-07).
    public init(modelContainer: ModelContainer, environment: StorageEnvironment = .live()) {
        self.modelContainer = modelContainer
        modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
        sequenceCounter = environment.sequenceCounter
        lastItemStore = environment.lastItemStore
        linkPreviews = environment.linkPreviews
        recognizedTexts = environment.recognizedTexts
        linkPreviewCache = environment.linkPreviewCache
        previewSealer = environment.previewSealer
        imageScreener = environment.imageScreener
        textRecognizer = environment.textRecognizer
        embedder = environment.embedder
        remoteGIFFetcher = environment.remoteGIFFetcher
        remoteGIFOutcomeFetcher = environment.remoteGIFOutcomeFetcher
        onGIFRefused = environment.onGIFRefused
        clock = environment.clock
        rules = environment.rules
        loadDeviceID = environment.deviceID
        keyRotator = environment.keyRotator
        resolver = environment.sourceApps
        pixelDigest = environment.pixelDigest
        undoHistory = environment.undoHistory
        wipeSuggestionLedger = environment.wipeSuggestionLedger
        skipSensitiveMedia = environment.skipSensitiveMedia
        skipExplicitLinks = environment.skipExplicitLinks
        nsfwModeProvider = environment.nsfwMode ?? { NSFWMode.current() }
        learnedRules = environment.learnedRules
        searchHistory = environment.searchHistory
    }

    /// What the person taught on this device (ADR 0003); a choice made in a view goes through `ClipEditor`.
    public nonisolated let learnedRules: LearnedRuleStore
    /// Recent searches sealed at rest (ADR 0002); wiped by Clear History and Clear Everything.
    public nonisolated let searchHistory: SearchHistoryStore

    /// Read by the app for the Edit menu and the banner; written only through this service and `ClipEditor`.
    public nonisolated let undoHistory: UndoHistory
    let wipeSuggestionLedger: (@Sendable () -> Void)?
    let skipSensitiveMedia: @Sendable () -> Bool
    let skipExplicitLinks: @Sendable () -> Bool
    let nsfwModeProvider: @Sendable () -> NSFWMode
    let encryption = BlobEncryption()
    let keyRotator: @Sendable () throws -> Void
    let resolver: any SourceAppResolving
    let pixelDigest: @Sendable (Data) -> Data?
    /// Tracks the single most-recently-ingested hash with its timestamp. Used only to suppress
    /// the very-rapid re-capture of the *current latest* item (e.g. multiple paste echoes within
    /// a few hundred ms). Any other re-copy — including copying an older item again — must
    /// fall through to the contentHash dedup branch so its timestamp is bumped and it rises
    /// back to the top of history.
    var lastIngestedHash: (hash: String, seenAt: Date)?
    var applyMayHaveTombstones = true
    /// The clip the last local ingest created (not one it re-dated), which a double ⌘C appends away (`appendToLatest`).
    var lastInsertedClip: (id: UUID, at: Date)?

    /// Retained for the lifetime of the actor so SequenceCounter preserves its in-memory
    /// counter across successive ingest calls — recreating it on every call would reload from
    /// UserDefaults and could emit duplicate sequence numbers under rapid ingestion.
    private let sequenceCounter: SequenceCounter
    private let loadDeviceID: @Sendable () throws -> String
    /// Cached after first Keychain lookup; the device ID never changes within a session.
    private var cachedDeviceID: String?

    /// Where the latest clip is mirrored for the CLI and AppleScript; injectable so tests do not share the real file.
    public let lastItemStore: any LastItemStoring

    let linkPreviews: LinkPreviewImageStore
    let recognizedTexts: RecognizedTextStore
    let linkPreviewCache: LinkPreviewCache

    /// Seals a preview with the given associated data; nil seals with the install's key.
    let previewSealer: (@Sendable (Data, Data) throws -> BlobEncryption.EncryptedEnvelope)?

    /// Decides whether a captured picture is sensitive.
    let imageScreener: any ImageSensitivityScreening

    /// Finds text in images.
    public let textRecognizer: any TextRecognizing

    /// Computes the search vector for new text clips. Only a normal launch loads the on-device language model; a test
    /// host gets none unless its environment names one, so no vector arrives from the background at a random moment.
    let embedder: any TextEmbedding

    var similarity = SimilarityIndex()
    var similarityEpoch: UInt64 = 0
    var hasLoadedSimilarityIndex = false
    var historyWipeGeneration: UInt64 = 0
    var pendingEmbeddings: [UUID: Task<Void, Never>] = [:]
    var pendingAnalyses: [UUID: Task<Void, Never>] = [:]
    var inFlightGIFUpgrades: Set<UUID> = []
    var pendingItemTasks: [UUID: Set<UUID>] = [:]
    let remoteGIFFetcher: (@Sendable (URL) async -> Data?)?
    let remoteGIFOutcomeFetcher: (@Sendable (URL) async -> RemoteGIFOutcome)?
    let onGIFRefused: (@Sendable (String) async -> Void)?
    var runningAnalyses = 0
    var analysisQueue: [CheckedContinuation<Void, Never>] = []

    /// The clock, which a test moves to cross the 30-second dedup window. Starts as the environment's.
    public var clock: @Sendable () -> Date

    /// Ingest rules applied to text content before storage. Update via `updateRules(_:)`.
    public var rules: ClipboardRules

    /// True while Hide Clip Contents or screen-sharing cover is active; prevents `last-item.json` writes.
    var isContentCovered = false

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    func insert(
        _ incoming: PasteboardCapture,
        preferredItemID: UUID? = nil,
        collectionID: UUID? = nil,
        options: IngestOptions
    ) async throws
    -> InsertedClip? {
        let generation = historyWipeGeneration
        let incomingBytes = incoming.oversizedByteCount ?? incoming.payload.count
        if ClipSizePolicy.isTooLarge(byteCount: incomingBytes, typeIdentifier: incoming.typeIdentifier) {
            throw ClipSizePolicy.TooLarge(message: ClipSizePolicy.message(
                byteCount: incomingBytes, typeIdentifier: incoming.typeIdentifier
            ))
        }
        let capture = try await verifiedLocalCapture(incoming, screensExplicitLinks: options.screensExplicitLinks)
        try checkHistoryWipe(generation)
        let now = clock()
        let wholeIngest = PerfSignposts.copy.begin("ingest")
        let stages = PerfStages(PerfSignposts.copy, first: "dedup")
        defer {
            stages.finish()
            wholeIngest.end()
        }

        // 1. Suppress only the very-rapid re-capture of the *current latest* item (paste echo
        //    or repeated trigger within 2s). A re-copy of any OTHER item must fall through to
        //    the contentHash branch so its timestamp pops.
        // The watcher hands over a plain SHA-256; only a keyed form is ever stored (see `ContentHash`).
        let validCollectionID = try validatedManualCollectionID(collectionID)
        let contentKey = try? encryption.loadOrCreateKey()
        let hash = ContentHash.stored(capture.contentHash, key: contentKey)
        let knownForms = ContentHash.candidates(for: capture.contentHash, key: contentKey)
        if options.recordsLocalCapture, !options.keepsSameText, let last = lastIngestedHash,
           last.hash == hash,
           now.timeIntervalSince(last.seenAt) < 2
        {
            if let validCollectionID, let existing = try modelContext.fetch(Self.holding(knownForms)).first,
               try !options.assignCollectionOnlyIfUnfiled || isUnfiled(existing.collectionID)
            {
                if existing.collectionID != validCollectionID {
                    existing.collectionID = validCollectionID
                    existing.collectionOrder = nil
                }
                try saveOrRollback()
            }
            return nil
        }

        // 2. Full-history dedup by contentHash. If this content already exists anywhere in the
        //    user's history, update the existing item's timestamp (pop to top) rather than
        //    creating a duplicate entry.
        let descriptor = Self.holding(knownForms)
        if !options.keepsSameText, try await popExistingDuplicate(
            matching: descriptor,
            hash: hash,
            now: options.bumpsExistingDuplicate ? now : capture.timestamp,
            bundleID: capture.sourceBundleID,
            isRemote: capture.isRemote,
            onlyAdvanceTimestamp: !options.bumpsExistingDuplicate,
            collectionID: validCollectionID,
            assignCollectionOnlyIfUnfiled: options.assignCollectionOnlyIfUnfiled,
            recordsLocalCapture: options.recordsLocalCapture,
            wipeGeneration: generation
        ) {
            return nil
        }

        stages.next("classify")
        // 3. Classify type from pasteboard UTI, then ContentClassifier for text.
        let (clipType, classifiedLanguage) = clipboardType(
            for: capture.typeIdentifier, payloadString: capture.payloadString
        )

        // 4. For images, compute pHash and skip if visually identical to a recent capture
        //    (runs before OCR so duplicates are never OCR-processed twice)
        //    (Hamming ≤ 5 against the last 50 stored images). This deduplicates screenshots
        //    taken milliseconds apart that differ only in timestamp metadata.
        stages.next("perceptualHash")
        var pixelWidth: Int?
        var pixelHeight: Int?
        var readings = PictureFingerprint.Readings()
        if clipType == .image,
           let probed = await PictureFingerprint.ingestImage(capture.payload, readingSignals: true)
        {
            pixelWidth = probed.width
            pixelHeight = probed.height
            readings = probed.readings
        }
        let perceptualHash = readings.hash
        if options.checksLookalikePicture,
           let pHash = perceptualHash,
           let similarID = await perceptualDuplicate(
               of: pHash, payload: capture.payload, fingerprint: readings.fingerprint,
               pixelWidth: pixelWidth, pixelHeight: pixelHeight
           )
        {
            try checkHistoryWipe(generation)
            if options.popsLookalikePicture {
                let appRecord = await resolveDuplicateSource(
                    isRemote: capture.isRemote, bundleID: capture.sourceBundleID
                )
                try checkHistoryWipe(generation)
                var byID = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == similarID })
                byID.fetchLimit = 1
                if let liveSimilar = try modelContext.fetch(byID).first, !liveSimilar.isDeleted {
                    let targetDate = options.bumpsExistingDuplicate
                        ? now : max(liveSimilar.timestamp, capture.timestamp)
                    if options.bumpsExistingDuplicate || targetDate > liveSimilar.timestamp {
                        let copiedHere = options.bumpsExistingDuplicate && options.recordsLocalCapture
                        liveSimilar.moveForward(to: targetDate, copiedHere: copiedHere && !capture.isRemote)
                    }
                    applyDuplicateSource(
                        liveSimilar, isRemote: capture.isRemote, bundleID: capture.sourceBundleID, appRecord: appRecord
                    )
                    if let resolved = try validatedManualCollectionID(collectionID),
                       try !options.assignCollectionOnlyIfUnfiled || isUnfiled(liveSimilar.collectionID)
                    {
                        if liveSimilar.collectionID != resolved {
                            liveSimilar.collectionID = resolved
                            liveSimilar.collectionOrder = nil
                        }
                    }
                    try saveOrRollback()
                    return nil
                }
            } else {
                var byID = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == similarID })
                byID.fetchLimit = 1
                if let liveSimilar = try modelContext.fetch(byID).first, !liveSimilar.isDeleted {
                    return nil
                }
            }
        }

        // 5. Apply ingest rules to text content (URL tracking strip, whitespace normalization, etc.).
        stages.next("rules")
        let isLargeText = capture.payload.count > IngestAnalysisInput.backgroundTextBytes
        let (effectivePayload, effectiveString) = options.rewritesText && !isLargeText
            ? applyRules(to: capture, clipType: clipType)
            : (capture.payload, capture.payloadString)
        let payloadString = effectiveString ?? ""

        // 6. Judge the copy: the text in a picture (so it is searchable and a key in a screenshot is masked), the
        //    on-device model's verdict on a picture, the link check, and the scan of text for secrets. A picture or a
        //    very large text is saved first and judged afterwards, covered meanwhile (`analysisPending`); the rest is
        //    judged here, as before. OCR is skipped under UI test: the Vision model's cold start would delay every
        //    launch.
        let analysisInput = input(
            for: clipType, image: clipType == .image ? capture.payload : nil, text: payloadString,
            link: capture.payloadString, sourceURL: capture.sourceImageURL,
            needsPerceptualHash: clipType == .image && perceptualHash == nil
                && MediaDecoding.current.decodesInProcess,
            knownNSFW: options.knownNSFW, contentHash: hash
        )
        let judgedLater = analysisInput.runsInTheBackground
        var analysis = IngestAnalysis()
        if !judgedLater {
            stages.next("analysis")
            analysis = await Self.analyze(
                analysisInput, recognizer: textRecognizer, screener: imageScreener, precomputedNSFW: options.knownNSFW
            )
        }
        let ocrText = analysis.ocrText
        let detectedNSFW = options.knownNSFW ?? analysis.isNSFW
        let detectedSensitivity = analysis.sensitivity

        // 7. Resolve source app (bundle ID → name + icon + dominant color).
        stages.next("resolveSourceApp")
        let appRecord: SourceAppRecord? = if let bundleID = capture.sourceBundleID {
            await resolver.resolve(bundleID: bundleID)
        } else {
            nil
        }

        // A copy a password manager marked as concealed, kept because the person allowed that app, may be a username
        // or a password: it is hidden either way, and shown only on request.
        // Everything that can suspend comes before the duplicate check below, so that nothing does between that check
        // and the insert: two copies of the same thing arriving together must find each other.
        let deviceID = try cachedDeviceID ?? loadDeviceID()
        if deviceID != DeviceIdentity.unavailableID { cachedDeviceID = deviceID }
        let seqNum = await sequenceCounter.next()
        try checkHistoryWipe(generation)
        stages.next("recheckDuplicate")
        let sensitivity = detectedSensitivity ?? (capture.isConcealed
            ? SensitiveContentDetector.Result(
                category: .credential, maskedPreview: "Hidden by \(appRecord?.displayName ?? "another app")"
            )
            : nil)

        // The awaits above (reading the picture, resolving the app) let another ingest of the same copy run to the
        // end, so the duplicate check is made again now that nothing suspends before the insert.
        let resolvedCollectionID = try validatedManualCollectionID(collectionID)
        if !options.keepsSameText, try await popExistingDuplicate(
            matching: descriptor, hash: hash, now: options.bumpsExistingDuplicate ? now : capture.timestamp,
            bundleID: nil, onlyAdvanceTimestamp: !options.bumpsExistingDuplicate,
            collectionID: resolvedCollectionID,
            assignCollectionOnlyIfUnfiled: options.assignCollectionOnlyIfUnfiled,
            recordsLocalCapture: options.recordsLocalCapture
        ) { return nil }

        stages.next("encrypt")
        // 8. Encrypt raw payload (use effectivePayload so rule-transformed text is stored).
        let itemID = preferredItemID ?? UUID()
        let blobAAD = BlobEncryption.associatedData(itemID: itemID, field: .blob)
        let envelope = try encryption.encrypt(effectivePayload, associatedData: blobAAD)
        let richEnvelope: BlobEncryption.EncryptedEnvelope? = if let rich = capture.richPayload, !rich.isEmpty {
            try encryption.encrypt(JSONEncoder().encode(rich), associatedData: blobAAD)
        } else {
            nil
        }

        // 9. Build and insert models. A GIF the pasteboard did not name as one is stored as a GIF, so the grid plays
        // it.
        let storedMimeType: String = {
            if clipType == .image, capture.payload.isGIF { return "com.compuserve.gif" }
            return capture.typeIdentifier
        }()
        let blob = ClipboardBlob(
            encryptedData: envelope.ciphertext,
            nonceData: envelope.nonce,
            mimeType: storedMimeType,
            encryptedRichData: richEnvelope?.ciphertext,
            richNonceData: richEnvelope?.nonce
        )
        // A clip judged afterwards has no preview until it is judged: nothing readable is stored that a secret in it
        // could
        // be part of.
        let preview = judgedLater
            ? (sensitivity?.maskedPreview ?? "")
            : (sensitivity?.maskedPreview ?? ocrText ?? String(payloadString.prefix(500)))
        let sealed = try storedPreview(for: itemID, clipType: clipType, sensitivity: sensitivity, preview: preview)
        let storedPreview = sealed.plain
        let previewEnvelope = sealed.envelope
        blob.aadBound = true
        let item = ClipboardItem(
            id: itemID,
            timestamp: capture.timestamp,
            type: clipType,
            sourceBundleID: capture.sourceBundleID,
            sourceAppName: capture.isRemote ? PasteboardCapture.remoteSourceName : appRecord?.displayName,
            sourceDominantColorHex: appRecord?.dominantColorHex,
            previewText: storedPreview,
            sensitivity: sensitivity?.category,
            sensitivityMaskedPreview: previewEnvelope == nil ? sensitivity?.maskedPreview : nil,
            contentHash: hash,
            perceptualHash: perceptualHash,
            byteSize: effectivePayload.count,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            deviceID: deviceID,
            sequenceNumber: seqNum
        )
        item.previewCiphertext = previewEnvelope?.ciphertext
        item.previewNonce = previewEnvelope?.nonce
        item.previewAADBound = previewEnvelope != nil
        item.blob = blob
        item.detectedLanguage = classifiedLanguage
        item.textLength = clipType == .text || clipType == .code ? payloadString.count : 0
        item.isNSFW = detectedNSFW
        coverIfAppRuleApplies(to: item, capture: capture, rules: analysisInput.learned, knownNSFW: options.knownNSFW)
        item.analysisPending = judgedLater
        item.collectionID = resolvedCollectionID
        item.syncArrived = false
        item.takeOrigin(of: capture)
        applyMetadata(item, MetadataApplication(
            readings: readings, judgedLater: judgedLater, hasSensitivity: sensitivity != nil,
            text: payloadString, localURLTitle: capture.pasteboardTitle, storedMimeType: storedMimeType
        ))
        if capture.isConcealed {
            item.expiresAt = Self.concealedExpiry(timestamp: capture.timestamp, allowanceEnd: capture.concealedUntil)
            item.updateMetadata {
                $0.isConcealedCopy = true
                $0.concealedSourceBundleID = capture.concealedSourceBundleID ?? capture.sourceBundleID
            }
        }
        stages.next("save")
        modelContext.insert(item)
        modelContext.insert(blob)
        if options.commit { try saveOrRollback() }
        stages.finish()
        if options.recordsLocalCapture {
            lastIngestedHash = (hash, now)
            lastInsertedClip = (item.id, now)
        }

        // A browser's GIF is fetched only once the picture's verdict is in (ADR 0006): by the analysis when the
        // picture is judged afterwards, here when its verdict is already known.
        let gifSource = clipType == .image && !capture.payload.isGIF ? capture.sourceImageURL : nil
        let finish = { self.finishIngest(
            item: item, payloadString: payloadString, gifSource: gifSource,
            judgedLater: judgedLater, analysisInput: analysisInput
        ) }
        if options.commit { finish() }
        return InsertedClip(item: item, finish: finish)
    }

    /// Compute the sentence embedding for a text or code clip (on-device, detached utility task) and store it for
    /// semantic search.
    func startEmbedding(for item: ClipboardItem, text payloadString: String) {
        guard item.type == .text || item.type == .code, item.sensitivityRaw == nil, payloadString.count > 8 else {
            return
        }
        let hashToEmbed = item.contentHash
        let idToEmbed = item.id
        let textToEmbed = SemanticIndexer.embeddingInput(for: payloadString)
        let taskID = UUID()
        let embedder = embedder
        let task = Task.detached(priority: .utility) { [self] in
            if !Task.isCancelled, let data = await embedder.embed(text: textToEmbed), !Task.isCancelled {
                try? await self.storeEmbedding(itemID: idToEmbed, contentHash: hashToEmbed, embeddingData: data)
            }
            await self.finishEmbedding(taskID, for: idToEmbed)
        }
        trackBackgroundTask(taskID, for: idToEmbed, in: &pendingEmbeddings, task: task)
    }

    /// Every non-empty preview — including colors and masked secret previews — is stored as AES-GCM ciphertext bound
    /// to `itemID`, leaving zero plaintext previews in the SQLite store (ADR 0002).
    func storedPreview(
        for itemID: UUID, clipType _: ClipboardType, sensitivity _: SensitiveContentDetector.Result?, preview: String
    ) throws
    -> (plain: String, envelope: BlobEncryption.EncryptedEnvelope?) {
        if !preview.isEmpty, let data = preview.data(using: .utf8) {
            return try ("", sealPreview(data, itemID: itemID))
        }
        return (preview, nil)
    }

    // MARK: - Bulk deletion

    /// Why items are being deleted. Only the person's own delete is a statement that a clip must not come back; ageing
    /// out, Clear Everything and a restore are not, so a backup can still bring those clips back.
    public enum DeletionReason: Sendable {
        case user
        case retention
        case clear
        case restore
        /// A clip that will not decrypt: it cannot be pasted or backed up. No tombstone, so a readable copy in an
        /// earlier backup can still be restored.
        case unreadable
        /// A clip folded into another by a double ⌘C (the echo of its first press). No tombstone: the text lives on.
        case merged
        /// An addition (an import, a new snippet) taken back with Undo. No tombstone, so it can be added again.
        case undone
    }

    /// Tombstones older than this are forgotten: they would otherwise grow forever and travel in every backup.
    public static let tombstoneLifetime: TimeInterval = 365 * 86_400

    /// The one way to delete items: removes every other copy of the content (the last-item file) and, for
    /// `.user`, records a tombstone so sync and re-import cannot resurrect them. A retention sweep also forgets
    /// tombstones past `tombstoneLifetime`.
    @discardableResult
    public func deleteItems(ids: [UUID], reason: DeletionReason, recordsUndo: Bool = true) throws -> Int {
        let doomed = try modelContext.fetch(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { ids.contains($0.id) }
        ))
        let survivors = reason == .user ? try survivingHolders(of: doomed) : [:]
        let undoable = reason == .user && recordsUndo ? undoSnapshots(of: doomed, survivors: survivors) : nil
        let pages = doomed.filter { $0.type == .url }
            .compactMap { URL(string: $0.displayPreviewText.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .flatMap { [$0, LinkPreviewEligibility.fetchTarget(for: $0)].compactMap(\.self) }
        if reason == .user {
            try recordUserDeletionTombstones(for: doomed, survivors: survivors)
        }
        let hadImage = doomed.contains { $0.type == .image }
        let deletedIDs = doomed.map(\.id)
        try StoreMutationGate.withWriteLock(for: modelContainer) {
            for item in doomed {
                modelContext.delete(item)
            }
            if reason == .retention { try pruneOldTombstones() }
            try pruneEmptySnippetsCollectionIfNeeded()
            if reason == .clear {
                StorageCachePurge.clearPlaintextMemos()
            } else {
                StorageCachePurge.evictPlaintextMemos(for: deletedIDs)
            }
            try saveOrRollback()
        }
        if let undoable { undoHistory.record(UndoEntry(.clipsDeleted(undoable))) }
        cancelBackgroundTasks(for: deletedIDs)
        for deletedID in deletedIDs {
            ThumbnailService.invalidate(id: deletedID)
            BarcodeDetector.invalidate(id: deletedID)
        }
        deletedIDs.forEach { similarity.remove($0) }
        linkPreviews.delete(ids: deletedIDs)
        recognizedTexts.delete(ids: deletedIDs)
        linkPreviewCache.remove(pages)
        lastItemStore.clear(ifItemIDIn: Set(deletedIDs))
        sweepDragTempFiles(reason: reason, hadImage: hadImage, deletedIDs: deletedIDs)
        return deletedIDs.count
    }
}

private extension StorageService {
    func pruneOldTombstones(now: Date = .now) throws {
        let cutoff = now.addingTimeInterval(-Self.tombstoneLifetime)
        let expired = try modelContext.fetch(FetchDescriptor<DeletedItemTombstone>(
            predicate: #Predicate { $0.deletedAt < cutoff }
        ))
        expired.forEach { modelContext.delete($0) }
    }

    func sweepDragTempFiles(reason: DeletionReason, hadImage: Bool, deletedIDs: [UUID]) {
        if reason == .clear {
            PestoTempFolders.sweepAllDragFolders()
        } else if hadImage {
            PestoTempFolders.sweepDragFolders(forItemIDs: deletedIDs)
        }
    }

    func applyRules(to capture: PasteboardCapture, clipType: ClipboardType) -> (Data, String?) {
        guard let raw = capture.payloadString,
              clipType == .text || clipType == .url || clipType == .code else
        { return (
            capture.payload,
            capture.payloadString
        ) }
        let transformed = rules.apply(to: raw)
        return (Data(transformed.utf8), transformed)
    }
}

public extension StorageService {
    /// Deletes a single item by ID. Used for "burn after paste" items whose TTL has elapsed.
    /// Returns `true` if the item was found and deleted.
    @discardableResult
    func deleteItem(id: UUID) throws -> Bool {
        try deleteItems(ids: [id], reason: .user) == 1
    }

    func updateClock(_ newClock: @escaping @Sendable () -> Date) {
        clock = newClock
    }
}

func clipboardType(
    for typeIdentifier: String,
    payloadString: String?
)
-> (type: ClipboardType, detectedLanguage: String?) {
    switch typeIdentifier {
    case "public.png", "public.tiff", "public.jpeg", "public.heic", "org.webmproject.webp", "public.webp",
         "com.compuserve.gif", "public.gif", "com.adobe.pdf", "public.svg-image": return (.image, nil)
    case "public.file-url": return (.file, nil)
    default:
        let result = ContentClassifier.classify(text: payloadString ?? "")
        return (result.type, result.detectedLanguage)
    }
}
