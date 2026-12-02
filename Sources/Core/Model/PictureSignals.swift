// SPDX-License-Identifier: MIT

/// What a picture's own file says about it, read once when it is copied (ADR 0088): whether it is a screen capture or a
/// camera's photo, and whether it has real transparency. Never the camera's name or anything else it records.
public struct PictureSignals: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case photo
        case screenCapture
    }

    /// nil when the file says neither, or names a kind written by a later version.
    public var kind: Kind?
    public var hasTransparency: Bool

    public init(kind: Kind? = nil, hasTransparency: Bool = false) {
        self.kind = kind
        self.hasTransparency = hasTransparency
    }

    /// Sealed with the rest of `ItemMetadata`: a kind this version does not know must not make the title and note
    /// unreadable with it.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try? container.decodeIfPresent(Kind.self, forKey: .kind)
        hasTransparency = try container.decodeIfPresent(Bool.self, forKey: .hasTransparency) ?? false
    }
}
