// SPDX-License-Identifier: MIT
import Foundation

/// What the app keeps ready for its Recent Clips widget (ADR 0023), sealed in the app group: the newest clips
/// that may be shown outside Pesto, the collections a widget may be set to and their clips (ADR 0023), and the theme's
/// colors, which the widget cannot read from the app's settings.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public struct Theme: Codable, Equatable, Sendable {
        public let lightGround: String
        public let darkGround: String
        public let lightAccent: String
        public let darkAccent: String

        public init(lightGround: String, darkGround: String, lightAccent: String, darkAccent: String) {
            self.lightGround = lightGround
            self.darkGround = darkGround
            self.lightAccent = lightAccent
            self.darkAccent = darkAccent
        }

        public func ground(dark: Bool) -> String {
            dark ? darkGround : lightGround
        }

        public func accent(dark: Bool) -> String {
            dark ? darkAccent : lightAccent
        }
    }

    public let createdAt: Date
    public let theme: Theme
    /// The newest clips, pinned or not.
    public let clips: [WidgetClip]
    /// The newest pinned clips, for a widget set to show Pinned.
    public let pinned: [WidgetClip]
    /// The collections a widget may be set to show, in the order Pesto lists them.
    public let collections: [WidgetCollection]
    /// Each collection's clips in the collection's order; an id names a clip in `clips`, `pinned` or `collectionClips`.
    public let collectionClipIDs: [UUID: [UUID]]
    /// The clips a collection shows that neither `clips` nor `pinned` holds, each once.
    public let collectionClips: [WidgetClip]

    /// The History Lock is on and the person keeps clips off the Home Screen while it is: the widget says Locked.
    public let isLocked: Bool
    /// The Mac is covering clip contents (Hide Clip Contents, or a screen share it detected): the widget says so and
    /// holds no clip (ADR 0023). iOS never writes it.
    public let isHidden: Bool
    /// When History Lock grace expires on iOS (if `showsClipsOutsideWhileLocked` is off): once reached, the widget
    /// switches to Locked even while Pesto is suspended in the background.
    public let expiresAt: Date?
    /// Each shown app's icon once, by bundle ID (ADR 0023): a PNG of at most `SourceAppIcons.maxIconBytes`.
    public let appIcons: [String: Data]
    /// Each shown picture's thumbnail once, by clip ID (ADR 0023), so a clip listed in both recent and pinned
    /// (or a collection) never duplicates thumbnail bytes in the sealed payload.
    public let thumbnails: [UUID: Data]

    public init(
        createdAt: Date, theme: Theme, clips: [WidgetClip], pinned: [WidgetClip] = [],
        collections: [WidgetCollection] = [], collectionClipIDs: [UUID: [UUID]] = [:],
        collectionClips: [WidgetClip] = [], isLocked: Bool = false, isHidden: Bool = false,
        expiresAt: Date? = nil, appIcons: [String: Data] = [:], thumbnails: [UUID: Data] = [:]
    ) {
        self.createdAt = createdAt
        self.theme = theme
        self.clips = clips
        self.pinned = pinned
        self.collections = collections
        self.collectionClipIDs = collectionClipIDs
        self.collectionClips = collectionClips
        self.isLocked = isLocked
        self.isHidden = isHidden
        self.expiresAt = expiresAt
        self.appIcons = appIcons
        self.thumbnails = thumbnails
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        theme = try values.decode(Theme.self, forKey: .theme)
        clips = try values.decode([WidgetClip].self, forKey: .clips)
        pinned = try values.decode([WidgetClip].self, forKey: .pinned)
        collections = try values.decodeIfPresent([WidgetCollection].self, forKey: .collections) ?? []
        collectionClipIDs = try values.decodeIfPresent([UUID: [UUID]].self, forKey: .collectionClipIDs) ?? [:]
        collectionClips = try values.decodeIfPresent([WidgetClip].self, forKey: .collectionClips) ?? []
        isLocked = try values.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
        isHidden = try values.decodeIfPresent(Bool.self, forKey: .isHidden) ?? false
        expiresAt = try values.decodeIfPresent(Date.self, forKey: .expiresAt)
        appIcons = try values.decodeIfPresent([String: Data].self, forKey: .appIcons) ?? [:]
        thumbnails = try values.decodeIfPresent([UUID: Data].self, forKey: .thumbnails) ?? [:]
    }

    /// Resolves a clip's thumbnail from the snapshot-level map, falling back to any legacy per-clip thumbnail.
    public func thumbnail(for clip: WidgetClip) -> Data? {
        thumbnails[clip.id] ?? clip.thumbnail
    }

    /// Every thumbnail carried by this snapshot (deduplicated map plus any legacy per-clip thumbnails).
    public var allThumbnails: [UUID: Data] {
        var result = thumbnails
        for clip in allClips where result[clip.id] == nil {
            if let legacy = clip.thumbnail { result[clip.id] = legacy }
        }
        return result
    }

    public func isLockedAt(_ now: Date) -> Bool {
        if isLocked { return true }
        guard let expiresAt else { return false }
        return now < createdAt || now >= expiresAt
    }

    public func withExpiresAt(_ date: Date?) -> WidgetSnapshot {
        WidgetSnapshot(
            createdAt: createdAt, theme: theme, clips: clips, pinned: pinned,
            collections: collections, collectionClipIDs: collectionClipIDs,
            collectionClips: collectionClips, isLocked: isLocked, isHidden: isHidden,
            expiresAt: date, appIcons: appIcons, thumbnails: thumbnails
        )
    }

    /// Returns a narrowed snapshot with `clipIDs` stripped immediately (0 ms privacy/deletion removal), pruning any
    /// orphaned thumbnails and app icons while waiting for the debounced full backfill.
    public func removing(clipIDs: Set<UUID>) -> WidgetSnapshot {
        guard !clipIDs.isEmpty else { return self }
        return pruned(
            clips: clips.filter { !clipIDs.contains($0.id) },
            pinned: pinned.filter { !clipIDs.contains($0.id) },
            collections: collections,
            collectionClipIDs: collectionClipIDs.mapValues { $0.filter { !clipIDs.contains($0) } },
            collectionClips: collectionClips.filter { !clipIDs.contains($0.id) }
        )
    }

    /// Returns a narrowed snapshot with a newly locked collection and all clips belonging to it (both those listed in
    /// `collectionClipIDs[collectionID]` and any additional `clipIDs` from `clips`, `pinned`, or smart collections)
    /// stripped immediately (0 ms privacy removal).
    public func removing(collectionID: UUID, clipIDs: Set<UUID> = []) -> WidgetSnapshot {
        let dropped = Set(collectionClipIDs[collectionID] ?? []).union(clipIDs)
        var keptIDs = collectionClipIDs
        keptIDs.removeValue(forKey: collectionID)
        keptIDs = keptIDs.mapValues { $0.filter { !dropped.contains($0) } }
        return pruned(
            clips: clips.filter { !dropped.contains($0.id) },
            pinned: pinned.filter { !dropped.contains($0.id) },
            collections: collections.filter { $0.id != collectionID },
            collectionClipIDs: keptIDs,
            collectionClips: collectionClips.filter { !dropped.contains($0.id) }
        )
    }

    private func pruned(
        clips: [WidgetClip], pinned: [WidgetClip], collections: [WidgetCollection],
        collectionClipIDs: [UUID: [UUID]], collectionClips: [WidgetClip]
    )
    -> WidgetSnapshot {
        let remaining = clips + pinned + collectionClips
        let keptIDs = Set(remaining.map(\.id))
        let keptBundles = Set(remaining.compactMap(\.sourceBundleID))
        return WidgetSnapshot(
            createdAt: createdAt, theme: theme, clips: clips, pinned: pinned,
            collections: collections, collectionClipIDs: collectionClipIDs,
            collectionClips: collectionClips, isLocked: isLocked, isHidden: isHidden,
            expiresAt: expiresAt,
            appIcons: appIcons.filter { keptBundles.contains($0.key) },
            thumbnails: thumbnails.filter { keptIDs.contains($0.key) }
        )
    }

    /// Returns the same snapshot with freshly decoded thumbnails merged once by clip id.
    public func attachingThumbnails(_ newThumbnails: [UUID: Data]) -> WidgetSnapshot {
        guard !newThumbnails.isEmpty else { return self }
        var merged = thumbnails
        for (id, data) in newThumbnails where merged[id] == nil {
            merged[id] = data
        }
        return WidgetSnapshot(
            createdAt: createdAt, theme: theme, clips: clips, pinned: pinned,
            collections: collections, collectionClipIDs: collectionClipIDs,
            collectionClips: collectionClips, isLocked: isLocked, isHidden: isHidden,
            expiresAt: expiresAt, appIcons: appIcons, thumbnails: merged
        )
    }

    /// The same snapshot with the icons of the apps it shows, as `icon` gives them (read where the app's icons live:
    /// the Mac's icon cache, the iPhone's catalog).
    public func attachingAppIcons(_ icon: (String) -> Data?) -> WidgetSnapshot {
        WidgetSnapshot(
            createdAt: createdAt, theme: theme, clips: clips, pinned: pinned,
            collections: collections, collectionClipIDs: collectionClipIDs,
            collectionClips: collectionClips, isLocked: isLocked, isHidden: isHidden,
            expiresAt: expiresAt,
            appIcons: SourceAppIcons.collect(
                for: (clips + pinned + collectionClips).map(\.sourceBundleID),
                maxApps: WidgetSnapshotPolicy.maxAppIcons, maxBytes: WidgetSnapshotPolicy.maxAppIconBytes,
                icon: icon
            ),
            thumbnails: thumbnails
        )
    }

    public func clips(from source: WidgetClipSource) -> [WidgetClip] {
        switch source {
        case .recent: clips
        case .pinned: pinned
        case let .collection(id): id.map(clips(inCollection:)) ?? []
        }
    }

    public func collection(id: UUID) -> WidgetCollection? {
        collections.first { $0.id == id }
    }

    /// A collection's clips in its order; none for a collection the snapshot does not carry.
    public func clips(inCollection id: UUID) -> [WidgetClip] {
        guard collection(id: id) != nil, let ids = collectionClipIDs[id] else { return [] }
        return ids.compactMap(clip(id:))
    }

    /// Every clip the snapshot holds, each once.
    public var allClips: [WidgetClip] {
        var seen: Set<UUID> = []
        return (clips + pinned + collectionClips).filter { seen.insert($0.id).inserted }
    }

    /// The clip with this id in any list.
    public func clip(id: UUID) -> WidgetClip? {
        clips.first { $0.id == id } ?? pinned.first { $0.id == id } ?? collectionClips.first { $0.id == id }
    }

    public static func locked(theme: Theme, at date: Date) -> WidgetSnapshot {
        WidgetSnapshot(createdAt: date, theme: theme, clips: [], isLocked: true)
    }

    public static func hidden(theme: Theme, at date: Date) -> WidgetSnapshot {
        WidgetSnapshot(createdAt: date, theme: theme, clips: [], isHidden: true)
    }

    public static func empty(theme: Theme, at date: Date) -> WidgetSnapshot {
        WidgetSnapshot(createdAt: date, theme: theme, clips: [])
    }
}
