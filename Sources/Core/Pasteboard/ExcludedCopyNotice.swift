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
    private static let maxDeclaredSourceBytes = 512

    /// Reads `org.nspasteboard.source` only when present in `types` so ordinary copies incur zero extra pasteboard
    /// reads (`PasteboardBoundedReadTests`). Bounded to 512 bytes and used strictly as an additive denylist signal.
    func readDeclaredSourceBundleID(types: [NSPasteboard.PasteboardType]) -> String? {
        let sourceType = NSPasteboard.PasteboardType(ExclusionRules.sourceBundleType)
        guard types.contains(sourceType) else { return nil }
        let raw: String? = switch pasteboard.boundedData(forType: sourceType, maxBytes: Self.maxDeclaredSourceBytes) {
        case let .data(bytes):
            String(data: bytes, encoding: .utf8)
        case .missing:
            pasteboard.string(forType: sourceType)
        case .tooLarge:
            nil
        }
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              trimmed.utf8.count <= Self.maxDeclaredSourceBytes else { return nil }
        return trimmed
    }

    /// Emits a notice only when a non-concealed copy was dropped because a frontmost/recent excluded app was in front
    /// (never when the pasteboard itself declared an excluded `org.nspasteboard.source`).
    func emitExcludedNotice(
        reason: ExclusionRules.BlockReason,
        typeIdentifiers: [String],
        sources: [String?],
        declaredSource: String? = nil,
        changeCount: Int
    ) async {
        let declaredExcluded = declaredSource.map { exclusionRules.isExcluded($0) } ?? false
        guard reason == .excludedApp,
              !declaredExcluded,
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
    /// - Refuses remote Universal Clipboard items (`RemoteCopyMarkers`) so manual keep never starts a transfer.
    /// - Refuses any item carrying `ExclusionRules.concealedTypeMarkers` (Invariant #6 is never bypassed).
    /// - Re-checks `changeCount` after rich-text flattening so a newer copy is never clobbered.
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
        let declaredExcluded = readDeclaredSourceBundleID(types: types)
            .map { exclusionRules.isExcluded($0) } ?? false
        guard !declaredExcluded,
              !RemoteCopyMarkers.isFromAnotherDevice(types: typeIdentifiers),
              !typeIdentifiers.contains(where: ExclusionRules.concealedTypeMarkers.contains) else
        {
            excludedNoticeHandler?(nil)
            return nil
        }
        guard let selection = readSelection(for: types, isRemote: false),
              pasteboard.changeCount == expectedChangeCount else
        {
            if pasteboard.changeCount == expectedChangeCount { excludedNoticeHandler?(nil) }
            return nil
        }
        guard let resolvedSelection = await flattenSelectionIfNeeded(selection),
              pasteboard.changeCount == expectedChangeCount else
        {
            if pasteboard.changeCount == expectedChangeCount { excludedNoticeHandler?(nil) }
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
