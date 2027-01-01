// SPDX-License-Identifier: MIT
import Foundation

/// Result of fetching a remote GIF referenced by a browser's Copy Image (B51).
public enum RemoteGIFOutcome: Equatable, Sendable {
    case data(Data)
    case tooLarge
    case failed
}

/// Everything `StorageService` depends on that is not the store: where the latest clip is mirrored, who reads text out
/// of pictures, how new text is embedded, what the clock says. It is built once and handed to the service, so the
/// service reads no process-wide state of its own and a test builds the one it needs instead of patching a service
/// after the fact (W-07). `live()` is the app; the default is also what a test host gets, because a hosted test must
/// not write the real last-item file or load the language model.
public struct StorageEnvironment: Sendable {
    public var lastItemStore: any LastItemStoring
    public var linkPreviews: LinkPreviewImageStore
    public var recognizedTexts: RecognizedTextStore
    public var linkPreviewCache: LinkPreviewCache
    public var imageScreener: any ImageSensitivityScreening
    public var textRecognizer: any TextRecognizing
    public var embedder: any TextEmbedding
    /// Seals a preview with the given associated data; nil seals with the install's key. A test injects a failure.
    public var previewSealer: (@Sendable (Data, Data) throws -> BlobEncryption.EncryptedEnvelope)?
    /// When to try again to save the verdict on a picture or a long text. A test injects a store that refuses.
    public var verdictSaving = VerdictSaving()
    /// Fetches the GIF a browser's Copy Image named (ADR 0005); nil keeps the still the browser put on the pasteboard.
    public var remoteGIFFetcher: (@Sendable (URL) async -> Data?)?
    /// Typed variant of `remoteGIFFetcher` that distinguishes size-limit refusals (`.tooLarge`) from other failures.
    public var remoteGIFOutcomeFetcher: (@Sendable (URL) async -> RemoteGIFOutcome)?
    /// Surfaces a plain notice when an animated GIF download fails or exceeds the limit (B51).
    public var onGIFRefused: (@Sendable (String) async -> Void)?
    public var clock: @Sendable () -> Date
    public var rules: ClipboardRules
    /// Hands out the sequence numbers. One per service: two counters over the same key can emit a number twice.
    public var sequenceCounter: SequenceCounter
    /// Names this Mac on every clip; read on the first ingest.
    public var deviceID: @Sendable () throws -> String
    /// Replaces the install key once Clear Everything has deleted the rows (`StorageService.clearEverything`).
    public var keyRotator: @Sendable () throws -> Void
    /// What ⌘Z undoes; wiped with the history (ADR 0008).
    public var undoHistory: UndoHistory
    /// Wipes the suggestion ledger, decline counter and usage evidence when history is wiped or restored. In the app
    /// this points to AppDefaults.store; tests leave it nil unless verifying ledger reset.
    public var wipeSuggestionLedger: (@Sendable () -> Void)?
    public var skipSensitiveMedia: @Sendable () -> Bool
    public var skipExplicitLinks: @Sendable () -> Bool
    /// Provides the current display policy. Defaults to reading AppDefaults.store in live mode.
    public var nsfwMode: (@Sendable () -> NSFWMode)?
    /// The full decode that settles whether two pictures hold the same pixels. A test counts the calls.
    public var pixelDigest: @Sendable (Data) -> Data? = { PerceptualHasher.pixelDigest(imageData: $0) }
    /// Names the app a bundle ID belongs to. iOS cannot look one up (`UnknownSourceApps`).
    public var sourceApps: any SourceAppResolving = SourceApps.resolver()
    /// What the person taught on this device (ADR 0003). A test gets a file of its own.
    public var learnedRules: LearnedRuleStore = .shared
    /// Recent searches sealed under the install history key (ADR 0002). A test gets a file of its own.
    public var searchHistory: SearchHistoryStore = .shared

    public init(
        lastItemStore: any LastItemStoring, linkPreviews: LinkPreviewImageStore,
        recognizedTexts: RecognizedTextStore = RecognizedTextStore(),
        imageScreener: any ImageSensitivityScreening, textRecognizer: any TextRecognizing,
        embedder: any TextEmbedding,
        previewSealer: (@Sendable (Data, Data) throws -> BlobEncryption.EncryptedEnvelope)?,
        remoteGIFFetcher: (@Sendable (URL) async -> Data?)?, clock: @escaping @Sendable () -> Date,
        rules: ClipboardRules, sequenceCounter: SequenceCounter, deviceID: @escaping @Sendable () throws -> String,
        keyRotator: @escaping @Sendable () throws -> Void = { try BlobEncryption().rotateKey() },
        undoHistory: UndoHistory = UndoHistory(), linkPreviewCache: LinkPreviewCache = .shared,
        wipeSuggestionLedger: (@Sendable () -> Void)? = nil,
        nsfwMode: (@Sendable () -> NSFWMode)? = nil,
        skipSensitiveMedia: @escaping @Sendable () -> Bool = { false },
        skipExplicitLinks: @escaping @Sendable () -> Bool = { false }
    ) {
        self.lastItemStore = lastItemStore
        self.linkPreviews = linkPreviews
        self.recognizedTexts = recognizedTexts
        self.linkPreviewCache = linkPreviewCache
        self.imageScreener = imageScreener
        self.textRecognizer = textRecognizer
        self.embedder = embedder
        self.previewSealer = previewSealer
        self.remoteGIFFetcher = remoteGIFFetcher
        self.clock = clock
        self.rules = rules
        self.sequenceCounter = sequenceCounter
        self.deviceID = deviceID
        self.keyRotator = keyRotator
        self.undoHistory = undoHistory
        self.wipeSuggestionLedger = wipeSuggestionLedger
        self.nsfwMode = nsfwMode
        self.skipSensitiveMedia = skipSensitiveMedia
        self.skipExplicitLinks = skipExplicitLinks
    }

    /// The last-item file is the one preview kept in the clear, for the `pesto` command and AppleScript (ADR 0002).
    /// Neither exists on iOS, so there it is never written.
    static func lastItemStore(for mode: LaunchMode) -> any LastItemStoring {
        #if os(macOS)
        if mode == .hostedTests { return NoLastItemFile() }
        return FileLastItemStore()
        #else
        return NoLastItemFile()
        #endif
    }

    /// The app's choices. Outside a normal launch (a test host, a UI-test launch) the last-item file is not written
    /// and no language model is loaded.
    public static func live(
        rules: ClipboardRules = .init(),
        remoteGIFFetcher: (@Sendable (URL) async -> Data?)? = nil,
        remoteGIFOutcomeFetcher: (@Sendable (URL) async -> RemoteGIFOutcome)? = nil,
        onGIFRefused: (@Sendable (String) async -> Void)? = nil
    )
    -> StorageEnvironment {
        let mode = LaunchMode.current
        let wipeLedger: (@Sendable () -> Void)? = if mode == .hostedTests {
            nil
        } else {
            { @Sendable in SuggestionWipe.wipe() }
        }
        let strictContentEnabled: @Sendable () -> Bool = {
            mode.usesSystemIntegrations && AppDefaults.store.value(for: Setting.skipSensitiveMedia)
        }
        var environment = StorageEnvironment(
            lastItemStore: lastItemStore(for: mode),
            linkPreviews: LinkPreviewImageStore(),
            imageScreener: OnDeviceImageScreener(),
            textRecognizer: OCRService(),
            embedder: mode.usesSystemIntegrations ? SemanticIndexer.shared : NoEmbedding(),
            previewSealer: nil,
            remoteGIFFetcher: remoteGIFFetcher,
            clock: { .now },
            rules: rules,
            sequenceCounter: SequenceCounter(defaults: AppDefaults.store),
            deviceID: { DeviceIdentity.current() },
            wipeSuggestionLedger: wipeLedger,
            skipSensitiveMedia: strictContentEnabled,
            skipExplicitLinks: strictContentEnabled
        )
        environment.remoteGIFOutcomeFetcher = remoteGIFOutcomeFetcher
        environment.onGIFRefused = onGIFRefused
        return environment
    }

    /// `live()` with what a test wants different. The last-item file and the language model stay off whatever the host.
    public static func testing(_ configure: (inout StorageEnvironment) -> Void = { _ in }) -> StorageEnvironment {
        var environment = live()
        environment.lastItemStore = NoLastItemFile()
        environment.embedder = NoEmbedding()
        environment.wipeSuggestionLedger = nil
        environment.recognizedTexts = RecognizedTextStore(
            directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("pesto-test-recognized-text-\(UUID().uuidString)", isDirectory: true)
        )
        environment.linkPreviewCache = LinkPreviewCache(
            fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("pesto-test-link-previews-\(UUID().uuidString)")
                .appendingPathComponent("metadata-cache.sealed")
        )
        environment.learnedRules = LearnedRuleStore(
            fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("pesto-test-learned-rules-\(UUID().uuidString)")
                .appendingPathComponent("learned-sensitivity.sealed"),
            isEnabled: { true }
        )
        environment.searchHistory = SearchHistoryStore(
            fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("pesto-test-search-history-\(UUID().uuidString)")
                .appendingPathComponent(SearchHistoryStore.fileName)
        )
        configure(&environment)
        return environment
    }
}
