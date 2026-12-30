// SPDX-License-Identifier: MIT

/// What a picture's own file says about it, read once when it is copied (ADR 0006): whether it is a screen capture or a
/// camera's photo, whether it has real transparency, and (for transparent pictures) whether opaque pixels are
/// predominantly light (`true`) or dark (`false`) so cards can apply a subtle studio matte only when contrast is low.
/// Never records the camera's name or any EXIF identifying metadata.
public struct PictureSignals: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case photo
        case screenCapture
    }

    /// nil when the file says neither, or names a kind written by a later version.
    public var kind: Kind?
    public var hasTransparency: Bool
    /// For transparent pictures: `true` if opaque pixels are predominantly light (> 0.72 luminance), `false` if dark
    /// (< 0.28 luminance), or `nil` when mid-tone / opaque / unknown.
    public var isPredominantlyLight: Bool?

    public init(kind: Kind? = nil, hasTransparency: Bool = false, isPredominantlyLight: Bool? = nil) {
        self.kind = kind
        self.hasTransparency = hasTransparency
        self.isPredominantlyLight = isPredominantlyLight
    }

    /// Whether a transparent picture would vanish against the given card appearance (`isDark`) and needs a subtle
    /// adaptive studio matte (C6).
    public func needsAdaptiveMatte(onDarkCard isDark: Bool) -> Bool {
        guard hasTransparency, let isLight = isPredominantlyLight else { return false }
        return isDark ? !isLight : isLight
    }

    /// Sealed with the rest of `ItemMetadata`: a kind this version does not know must not make the title and note
    /// unreadable with it.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try? container.decodeIfPresent(Kind.self, forKey: .kind)
        hasTransparency = try container.decodeIfPresent(Bool.self, forKey: .hasTransparency) ?? false
        isPredominantlyLight = try container.decodeIfPresent(Bool.self, forKey: .isPredominantlyLight)
    }
}
