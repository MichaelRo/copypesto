// SPDX-License-Identifier: MIT

/// The screenshot tools whose pictures are screen captures (ADR 0080): their words run to the edges, so they are
/// cropped less. A capture pasted from elsewhere counts when its own file says it is a screenshot (ADR 0088).
public enum ScreenCaptureApps {
    public static let bundleIDs: Set<String> = [
        "com.apple.screencaptureui",
        "com.apple.Screenshot",
        "pl.maketheweb.cleanshotx",
        "cc.ffitch.shottr"
    ]

    public static func isCapture(sourceBundleID: String?, signals: PictureSignals?) -> Bool {
        signals?.kind == .screenCapture || (sourceBundleID.map(bundleIDs.contains) ?? false)
    }
}
