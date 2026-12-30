// SPDX-License-Identifier: MIT
public enum DragTypes {
    public static let textIdentifiers = ["public.utf8-plain-text", "public.plain-text"]
    public static let filenamesPboardType = "NSFilenamesPboardType"
    public static let clipIDType = "\(AppIdentity.bundleID).clip-id"
    public static let collectionIDType = "\(AppIdentity.bundleID).collection-id"

    private static let png = "public.png"
    private static let gif = "com.compuserve.gif"
    public static let svg = "public.svg-image"
    public static let pdf = "com.adobe.pdf"
    private static let webp = "org.webmproject.webp"
    private static let directImageTypes: Set<String> = [
        "public.png", "public.tiff", "public.jpeg", "public.heic", "com.compuserve.gif", svg, pdf, webp
    ]

    /// The stored type first, so the receiver gets the original bytes; PNG after it as a universal fallback.
    /// PDFs stay `com.adobe.pdf` alone (never mislabelled as PNG). Bytes are never labelled with a type they are not
    /// in.
    public static func imageIdentifiers(storedUTI: String) -> [String] {
        let stored = switch storedUTI {
        case "public.gif": gif
        case "public.webp": webp
        default: storedUTI
        }
        if stored == pdf { return [pdf] }
        guard directImageTypes.contains(stored) else { return [png] }
        return stored == png ? [png] : [stored, png]
    }
}
