// SPDX-License-Identifier: MIT
import Foundation
import UniformTypeIdentifiers

/// The id rides along visible to Pesto alone (`.ownProcess`), so a drop on a sidebar collection files the clip and a
/// drop back on the grid is not taken for a new copy.
@MainActor
enum ClipDrag {
    static let clipIDType = UTType(exportedAs: "net.copypesto.pesto.clip-id")
    static let collectionIDType = UTType(exportedAs: "net.copypesto.pesto.collection-id")

    static func provider(for content: ClipContent?, clipID: UUID) -> NSItemProvider {
        let provider: NSItemProvider
        switch content {
        case nil:
            provider = NSItemProvider()
        case let .text(text):
            provider = NSItemProvider(object: text as NSString)
        case let .link(url, _):
            provider = NSItemProvider(object: url as NSURL)
        case let .picture(data, typeIdentifier):
            provider = NSItemProvider()
            provider.registerDataRepresentation(forTypeIdentifier: typeIdentifier, visibility: .all) { completion in
                completion(data, nil)
                return nil
            }
        }
        register(clipID, for: clipIDType, on: provider)
        return provider
    }

    static func collectionProvider(for collectionID: UUID) -> NSItemProvider {
        let provider = NSItemProvider()
        register(collectionID, for: collectionIDType, on: provider)
        return provider
    }

    static func isOwnDrag(_ providers: [NSItemProvider]) -> Bool {
        providers.contains { $0.hasItemConformingToTypeIdentifier(clipIDType.identifier) }
    }

    static func clipID(in providers: [NSItemProvider]) async -> UUID? {
        await withCheckedContinuation { continuation in
            if !loadClipID(from: providers, then: { continuation.resume(returning: $0) }) {
                continuation.resume(returning: nil)
            }
        }
    }

    static func loadClipID(
        from providers: [NSItemProvider], then completion: @escaping @MainActor @Sendable (UUID?) -> Void
    )
    -> Bool {
        loadUUID(for: clipIDType, from: providers, then: completion)
    }

    static func loadCollectionID(
        from providers: [NSItemProvider], then completion: @escaping @MainActor @Sendable (UUID?) -> Void
    )
    -> Bool {
        loadUUID(for: collectionIDType, from: providers, then: completion)
    }

    private static func register(_ id: UUID, for type: UTType, on provider: NSItemProvider) {
        let idData = Data(id.uuidString.utf8)
        provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .ownProcess) { completion in
            completion(idData, nil)
            return nil
        }
    }

    private static func loadUUID(
        for type: UTType, from providers: [NSItemProvider],
        then completion: @escaping @MainActor @Sendable (UUID?) -> Void
    )
    -> Bool {
        let identifier = type.identifier
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(identifier) }) else {
            return false
        }
        provider.loadDataRepresentation(forTypeIdentifier: identifier) { data, _ in
            let id = data.flatMap { String(data: $0, encoding: .utf8) }.flatMap(UUID.init(uuidString:))
            Task { @MainActor in completion(id) }
        }
        return true
    }
}
