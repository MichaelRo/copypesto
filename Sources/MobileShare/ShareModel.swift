// SPDX-License-Identifier: MIT
import Foundation
import Observation
import os
import PestoExtensionCore
import UIKit

/// The share sheet's one job: read what was shared, show a Pesto-styled preview card, and on Save seal it into the
/// inbox.
@MainActor
@Observable
final class ShareModel {
    enum PreviewKind: Equatable {
        case text
        case link(host: String?)
        case picture
        case pdf
        case file(symbolName: String)
    }

    struct Preview: Equatable {
        let kind: PreviewKind
        let title: String
        let detail: String?
        let pictureData: Data?
        let previewImage: UIImage?
        let opensAppOnSave: Bool

        init(
            kind: PreviewKind,
            title: String,
            detail: String?,
            pictureData: Data?,
            opensAppOnSave: Bool = false
        ) {
            self.kind = kind
            self.title = title
            self.detail = detail
            self.pictureData = pictureData
            previewImage = pictureData.flatMap(UIImage.init(data:))
            self.opensAppOnSave = opensAppOnSave
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.kind == rhs.kind && lhs.title == rhs.title
                && lhs.detail == rhs.detail && lhs.pictureData == rhs.pictureData
                && lhs.opensAppOnSave == rhs.opensAppOnSave
        }
    }

    enum Completion: Equatable {
        case cancelled
        case saved(openURL: URL?)
    }

    enum Phase: Equatable {
        case reading
        case ready(Preview)
        case saved
        case refused(String)
    }

    private(set) var phase: Phase = .reading
    private(set) var opensAppAfterSave = false
    private(set) var collections: [ShareCollectionsSnapshot.Entry] = []
    var selectedCollectionID: UUID?
    @ObservationIgnored private var item: InboxItem?
    @ObservationIgnored private let inbox: SharedInbox?
    @ObservationIgnored private let loadCollections: @Sendable () -> [ShareCollectionsSnapshot.Entry]
    @ObservationIgnored private let finish: @MainActor (Completion) -> Void
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "Share")

    init(
        inbox: SharedInbox? = SharedInbox.current,
        loadCollections: @escaping @Sendable () -> [ShareCollectionsSnapshot.Entry] = ShareModel.readSealedCollections,
        finish: @escaping @MainActor (Completion) -> Void
    ) {
        self.inbox = inbox
        self.loadCollections = loadCollections
        self.finish = finish
    }

    func load(items: [NSExtensionItem]) async {
        let providers = items.flatMap { $0.attachments ?? [] }
        let suggestedTitle = Self.suggestedTitle(from: items, providers: providers)
        await load(providers, suggestedTitle: suggestedTitle)
    }

    func load(_ providers: [NSItemProvider], suggestedTitle: String? = nil) async {
        guard let inbox else { return refuse(.unavailable) }
        guard (try? inbox.publishedKey()) != nil else { return refuse(.noKey) }
        let loader = loadCollections
        collections = await Task.detached(priority: .userInitiated) { loader() }.value
        do {
            guard let result = try await InboxItemReader.read(from: providers) else {
                let types = providers.flatMap(\.registeredTypeIdentifiers).joined(separator: ", ")
                Self.logger.error("Nothing Pesto keeps among the shared types: \(types, privacy: .public)")
                return refuse(.unsupported)
            }
            let read = result.item
            item = read
            let previewPicture: Data? = if let existing = result.previewPictureData {
                existing
            } else if read.text == nil, read.fileURLText == nil,
                      read.typeIdentifier != InboxPolicy.collectionFileTypeIdentifier
            {
                await Task.detached(priority: .userInitiated) {
                    ImageDownsampler.thumbnailPNG(from: read.payload, maxPixel: 660)
                }.value
            } else {
                nil
            }
            phase = .ready(Self.makePreview(
                of: read, pictureData: previewPicture, byteSize: result.fileByteSize,
                suggestedTitle: suggestedTitle
            ))
        } catch let error as InboxError {
            Self.logger.error("A share was refused: \(String(describing: error), privacy: .public)")
            refuse(error)
        } catch {
            Self.logger.error("Reading a share failed: \(error.localizedDescription, privacy: .public)")
            refuse(.unsupported)
        }
    }

    func save() async {
        guard case let .ready(preview) = phase, let inbox, let pending = item else { return }
        item = nil
        do {
            let targetCollection = preview.opensAppOnSave ? nil : selectedCollectionID
            try inbox.deposit(pending.intoCollection(targetCollection))
            opensAppAfterSave = preview.opensAppOnSave
            phase = .saved
            let announcement = preview.opensAppOnSave
                ? String(localized: "Opening Pesto to import")
                : String(localized: "Saved to Pesto")
            UIAccessibility.post(notification: .announcement, argument: announcement)
            let targetURL = preview.opensAppOnSave ? AppLink.url(for: .importInbox) : nil
            try? await Task.sleep(for: .milliseconds(targetURL == nil ? 550 : 150))
            finish(.saved(openURL: targetURL))
        } catch let error as InboxError {
            refuse(error)
        } catch {
            Self.logger.error("Saving a share failed: \(error.localizedDescription, privacy: .public)")
            let message = String(localized: "Couldn\u{2019}t save to Pesto.")
            phase = .refused(message)
            UIAccessibility.post(notification: .announcement, argument: message)
        }
    }

    func cancel() {
        guard phase != .saved else { return }
        finish(.cancelled)
    }

    private func refuse(_ error: InboxError) {
        let message = Self.message(for: error)
        phase = .refused(message)
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    static func message(for error: InboxError) -> String {
        switch error {
        case .noKey: String(localized: "Open Pesto once first, then share again.")
        case .unavailable: String(localized: "Pesto can\u{2019}t receive shared content on this device.")
        case .full: String(localized: "Pesto has a lot waiting to be added. Open Pesto, then share again.")
        case .tooLarge: String(localized: "This is too large to save from the share sheet.")
        case .unsupported, .wrongKey, .damaged, .unsupportedVersion, .downgradeRefused:
            String(localized: "Pesto can\u{2019}t keep this kind of content.")
        }
    }

    static func preview(of item: InboxItem) -> String {
        if let fileText = item.fileURLText {
            return FileClip.summary(of: fileText).title
        }
        if item.typeIdentifier == InboxPolicy.collectionFileTypeIdentifier {
            return String(localized: "Pesto Collection")
        }
        if item.typeIdentifier == InboxPolicy.pdfTypeIdentifier {
            return String(localized: "PDF Document")
        }
        guard let text = item.text else { return String(localized: "Picture") }
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        return String(line.trimmingCharacters(in: .whitespaces).prefix(120))
    }

    static func makePreview(
        of item: InboxItem, pictureData: Data?, byteSize: Int?, suggestedTitle: String? = nil
    )
    -> Preview {
        let cleanedTitle = suggestedTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let preferredTitle = cleanedTitle?.isEmpty == false ? cleanedTitle : nil
        let formattedSize = byteSize.map {
            ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file)
        }
        if let fileText = item.fileURLText {
            let summary = FileClip.summary(of: fileText)
            let symbol = FileClip.symbolName(forText: fileText)
            let parts = [formattedSize, summary.subtitle.isEmpty ? nil : summary.subtitle].compactMap(\.self)
            return Preview(
                kind: .file(symbolName: symbol),
                title: summary.title.isEmpty ? (preferredTitle ?? String(localized: "File")) : summary.title,
                detail: parts.isEmpty ? nil : parts.joined(separator: " \u{00B7} "),
                pictureData: pictureData
            )
        }
        if item.typeIdentifier == InboxPolicy.collectionFileTypeIdentifier {
            let parts = [String(localized: "Opens Pesto to import"), formattedSize].compactMap(\.self)
            return Preview(
                kind: .file(symbolName: "tray.and.arrow.down"),
                title: preferredTitle ?? String(localized: "Pesto Collection"),
                detail: parts.joined(separator: " \u{00B7} "),
                pictureData: nil,
                opensAppOnSave: true
            )
        }
        if item.typeIdentifier == InboxPolicy.pdfTypeIdentifier {
            return Preview(
                kind: .pdf,
                title: preferredTitle ?? String(localized: "PDF Document"),
                detail: formattedSize,
                pictureData: pictureData
            )
        }
        if let text = item.text {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https", url.host?.isEmpty == false
            {
                let linkTitle = (preferredTitle != nil && preferredTitle != trimmed) ? preferredTitle : url.host
                return Preview(kind: .link(host: linkTitle), title: trimmed, detail: url.host, pictureData: nil)
            }
            return Preview(kind: .text, title: String(trimmed.prefix(400)), detail: nil, pictureData: nil)
        }
        return Preview(
            kind: .picture,
            title: preferredTitle ?? String(localized: "Picture"),
            detail: formattedSize,
            pictureData: pictureData
        )
    }

    static func suggestedTitle(from items: [NSExtensionItem], providers: [NSItemProvider]) -> String? {
        for item in items {
            if let title = item.attributedTitle?.string.trimmingCharacters(in: .whitespacesAndNewlines),
               !title.isEmpty
            {
                return String(title.prefix(120))
            }
            if let content = item.attributedContentText?.string.trimmingCharacters(in: .whitespacesAndNewlines),
               !content.isEmpty,
               !content.hasPrefix("http://"), !content.hasPrefix("https://")
            {
                return String(content.prefix(120))
            }
        }
        for provider in providers {
            if let name = provider.suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                return String(name.prefix(120))
            }
        }
        return nil
    }

    private nonisolated static func readSealedCollections() -> [ShareCollectionsSnapshot.Entry] {
        guard let file = SealedGroupFile.current(.shareCollections), file.exists else { return [] }
        let secrets = SharedKeychainSecretStore(accessGroup: AppIdentity.shareKeychainGroup(in: .main))
        let keys = SharedFileKeyStore(secrets: secrets, account: AppIdentity.shareKeyAccount)
        guard let key = try? keys.key() else { return [] }
        return (try? file.read(ShareCollectionsSnapshot.self, with: key).entries) ?? []
    }
}
