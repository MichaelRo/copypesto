// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import os

/// Empties the shared inbox into the history (ADR 0021): each file is opened with the app's private key and ingested
/// through `StorageService.ingest`, so the size limit, the secret scan, masking, sealing and sync apply as for any
/// copy. A file is removed once ingested, refused or found unreadable; only one the store failed to save is kept for
/// the next activation, until `InboxPolicy.maxAge`. Running it twice ingests nothing twice: an ingested file is gone,
/// and one ingested just before a crash is a duplicate ingest already recognises.
public struct InboxDrain: Sendable {
    public struct PendingCollectionFile: Equatable, Sendable {
        public let fileName: String
        public let data: Data

        public init(fileName: String, data: Data) {
            self.fileName = fileName
            self.data = data
        }
    }

    public struct Report: Equatable, Sendable {
        public var added = 0
        /// Over the size limit, or refused by ingest.
        public var refused = 0
        /// Would not open: sealed to another key, damaged, too large or too old.
        public var discarded = 0
        /// The store failed to save, or the file could not be read right now; kept for next time.
        public var kept = 0
        /// Exported `.pesto` collection files shared to Pesto, kept in the inbox until confirmed or declined.
        public var pendingCollectionFiles: [PendingCollectionFile] = []

        /// Bytes of exported `.pesto` collection files found in this drain pass.
        public var collectionFiles: [Data] {
            pendingCollectionFiles.map(\.data)
        }

        public init() {}

        public var problems: Int {
            refused + discarded
        }
    }

    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "Inbox")
    private let inbox: SharedInbox
    private let keyPair: InboxPrivateKeyPair
    private let clock: @Sendable () -> Date

    public init(
        inbox: SharedInbox, privateKey: Curve25519.KeyAgreement.PrivateKey, clock: @escaping @Sendable () -> Date = {
            .now
        }
    ) {
        self.inbox = inbox
        keyPair = InboxPrivateKeyPair(classical: privateKey, postQuantum: nil)
        self.clock = clock
    }

    public init(
        inbox: SharedInbox, keyPair: InboxPrivateKeyPair, clock: @escaping @Sendable () -> Date = { .now }
    ) {
        self.inbox = inbox
        self.keyPair = keyPair
        self.clock = clock
    }

    private struct DrainContext {
        let now: Date
        let maxCollectionFiles: Int?
        let skippingCollectionFileNames: Set<String>
        let lockedCollections: Set<UUID>
    }

    public func run(
        into service: StorageService,
        maxCollectionFiles: Int? = nil,
        skippingCollectionFileNames: Set<String> = [],
        lockedCollections: Set<UUID> = LockedCollections.current()
    ) async
    -> Report {
        var report = Report()
        let now = clock()
        for stray in inbox.strayFiles() where now.timeIntervalSince(SharedInbox.created(stray)) > 3600 {
            inbox.remove(stray)
        }
        let context = DrainContext(
            now: now,
            maxCollectionFiles: maxCollectionFiles,
            skippingCollectionFileNames: skippingCollectionFileNames,
            lockedCollections: lockedCollections
        )
        for url in inbox.pendingFiles() {
            await drain(url, context: context, into: service, report: &report)
        }
        return report
    }

    private func drain(
        _ url: URL,
        context: DrainContext,
        into service: StorageService,
        report: inout Report
    ) async {
        let now = context.now
        let rawBytes: Data
        do {
            rawBytes = try inbox.contents(of: url)
        } catch InboxError.tooLarge {
            Self.logger.error("Removed an oversized inbox file")
            inbox.remove(url)
            report.discarded += 1
            return
        } catch {
            Self.logger.error("Could not read an inbox file right now: \(String(describing: error), privacy: .public)")
            keepOrExpire(url, now: now, report: &report)
            return
        }
        let item: InboxItem
        do {
            item = try InboxEnvelope.open(rawBytes, with: keyPair)
        } catch {
            Self.logger.error("Removed an inbox file that did not open: \(String(describing: error), privacy: .public)")
            inbox.remove(url)
            report.discarded += 1
            return
        }
        if item.typeIdentifier == InboxPolicy.collectionFileTypeIdentifier {
            let name = url.lastPathComponent
            if context.skippingCollectionFileNames.contains(name) {
                report.kept += 1
                return
            }
            if let limit = context.maxCollectionFiles, report.pendingCollectionFiles.count >= limit {
                keepOrExpire(url, now: now, report: &report)
                return
            }
            // Keep the sealed file in the inbox until the person confirms or declines the import sheet (ADR 0021).
            report.pendingCollectionFiles.append(PendingCollectionFile(fileName: name, data: item.payload))
            return
        }
        do {
            let targetCollection = item.collectionID.flatMap { context.lockedCollections.contains($0) ? nil : $0 }
            try await service.ingest(
                Self.capture(of: item, now: now),
                bumpsExistingDuplicate: false,
                collectionID: targetCollection,
                assignCollectionOnlyIfUnfiled: true
            )
            inbox.remove(url)
            report.added += 1
        } catch is ClipSizePolicy.TooLarge {
            inbox.remove(url)
            report.refused += 1
        } catch {
            Self.logger.error("Ingesting a shared clip failed: \(error.localizedDescription, privacy: .public)")
            keepOrExpire(url, now: now, report: &report)
        }
    }

    private func keepOrExpire(_ url: URL, now: Date, report: inout Report) {
        if now.timeIntervalSince(SharedInbox.created(url)) > InboxPolicy.maxAge {
            inbox.remove(url)
            report.discarded += 1
        } else {
            report.kept += 1
        }
    }

    /// The capture ingest takes. A link is its text, which the classifier files as a link.
    public static func capture(of item: InboxItem, now: Date = .now) -> PasteboardCapture {
        let hash = item.payload.sha256Hex
        let isRemote = item.origin == .clipboard(isRemote: true)
        return PasteboardCapture(
            typeIdentifier: item.typeIdentifier, payload: item.payload, payloadString: item.text ?? item.fileURLText,
            timestamp: min(item.createdAt, now), contentHash: hash, isRemote: isRemote
        )
        .with(sourceImageURL: item.sourceImageURL)
        .with(captureMethod: item.origin == .share ? .share : .paste)
    }
}
