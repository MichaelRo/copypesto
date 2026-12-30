// SPDX-License-Identifier: MIT
import Foundation

/// Ephemeral, in-memory notice that the most recent non-concealed copy was skipped because an excluded app was in
/// front (for example, taking a screenshot with ⌃⇧⌘4 while 1Password stayed focused). Carries zero clip bytes, is never
/// persisted or synced, and expires automatically when the clipboard moves or after `lifetime`.
public struct ExcludedCopyNotice: Equatable, Sendable {
    public static let lifetime: TimeInterval = 120

    public let bundleID: String
    public let appName: String
    public let changeCount: Int
    public let droppedAt: Date

    public init(bundleID: String, appName: String, changeCount: Int, droppedAt: Date = .now) {
        self.bundleID = bundleID
        self.appName = appName
        self.changeCount = changeCount
        self.droppedAt = droppedAt
    }

    public func isCurrent(changeCount currentChangeCount: Int, now: Date = .now) -> Bool {
        currentChangeCount == changeCount && now.timeIntervalSince(droppedAt) <= Self.lifetime
    }
}

#if os(macOS)
import AppKit

extension PasteboardWatcher {
    /// Reads `org.nspasteboard.source` only when present in `types` so ordinary copies incur zero extra pasteboard
    /// reads (`PasteboardBoundedReadTests`). Used strictly as an additive denylist signal.
    func readDeclaredSourceBundleID(types: [NSPasteboard.PasteboardType]) -> String? {
        let sourceType = NSPasteboard.PasteboardType(ExclusionRules.sourceBundleType)
        guard types.contains(sourceType),
              let raw = pasteboard.string(forType: sourceType)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        return raw
    }

    func emitExcludedNotice(
        reason: ExclusionRules.BlockReason,
        typeIdentifiers: [String],
        sources: [String?],
        changeCount: Int
    ) async {
        guard reason == .excludedApp,
              !typeIdentifiers.contains(where: ExclusionRules.concealedTypeMarkers.contains),
              let bundleID = exclusionRules.firstExcludedBundleID(in: sources) else
        {
            excludedNoticeHandler?(nil)
            return
        }
        let resolvedName: String = if let known = ExclusionRules.defaultExcludedAppNames[bundleID] {
            known
        } else {
            await MainActor.run {
                NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.localizedName
                    ?? ExclusionRules.displayName(forExcludedBundleID: bundleID)
            }
        }
        let notice = ExcludedCopyNotice(
            bundleID: bundleID,
            appName: resolvedName,
            changeCount: changeCount,
            droppedAt: .now
        )
        excludedNoticeHandler?(notice)
    }

    /// Explicitly captures the live clipboard item when the user clicks **Keep This Clip** after a non-concealed copy
    /// was skipped while an excluded app was in front (ADR 0004).
    ///
    /// Security invariants enforced at click time:
    /// - Refuses when capturing is paused or `changeCount` has moved since the skipped copy.
    /// - Refuses any item carrying `ExclusionRules.concealedTypeMarkers` (Invariant #6 is never bypassed).
    /// - Attributes `frontmostBundleID: nil` so an unrelated screenshot isn't misattributed to the excluded app.
    /// - Routes through the normal `CapturePipeline` (encryption, OCR, `otpauth://` QR secret scan, NSFW screening).
    @discardableResult
    public func keepCurrentNonConcealedCopy(expectedChangeCount: Int) async -> Bool {
        guard let capture = await captureCurrentNonConcealed(expectedChangeCount: expectedChangeCount) else {
            return false
        }
        await withCheckedContinuation { continuation in
            enqueueDelivery(capture, completion: continuation)
        }
        return true
    }

    public func captureCurrentNonConcealed(expectedChangeCount: Int) async -> PasteboardCapture? {
        guard !isPaused, pasteboard.changeCount == expectedChangeCount else {
            excludedNoticeHandler?(nil)
            return nil
        }
        let types = pasteboard.types()
        let typeIdentifiers = types.map(\.rawValue)
        guard !typeIdentifiers.contains(where: ExclusionRules.concealedTypeMarkers.contains) else {
            excludedNoticeHandler?(nil)
            return nil
        }
        guard let selection = readSelection(for: types, isRemote: false),
              pasteboard.changeCount == expectedChangeCount,
              let resolvedSelection = await flattenSelectionIfNeeded(selection) else
        {
            return nil
        }
        let hash = Self.captureHash(for: resolvedSelection)
        boardHoldsUnrecordedCopy = false
        excludedNoticeHandler?(nil)
        return Self.makeCapture(
            from: resolvedSelection,
            bundleID: nil,
            hash: hash,
            isRemote: false,
            concealedAllowance: nil
        )
    }
}
#endif
