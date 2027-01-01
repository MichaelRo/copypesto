// SPDX-License-Identifier: MIT
import Foundation
import os

/// Loads a card's picture again when a load comes back empty. A card asks once per appearance, so without this a load
/// that lost a race (sync or the secret check touched the clip while its picture was being made) left the placeholder
/// until the card was built again. `ThumbnailService` logs why each load failed.
@MainActor
public enum PictureLoadRetry {
    public static let delays: [Duration] = [.milliseconds(300), .seconds(2)]

    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "PictureLoad")

    /// `mayRetry` is asked before every further attempt: a load thrown away because the history locked must not put a
    /// decrypted picture back.
    public static func load<Value>(
        delays: [Duration] = PictureLoadRetry.delays,
        mayRetry: () -> Bool = { true },
        attempt: () async -> Value?
    ) async
        -> Value?
    {
        if let value = await attempt() { return value }
        for (index, delay) in delays.enumerated() {
            guard !Task.isCancelled else { return nil }
            do {
                try await Task.sleep(for: delay)
            } catch {
                return nil
            }
            guard mayRetry() else { return nil }
            if let value = await attempt() {
                logger.notice("A card's picture loaded on attempt \(index + 2, privacy: .public)")
                return value
            }
        }
        if !Task.isCancelled {
            logger.error("A card's picture did not load after \(delays.count + 1, privacy: .public) attempts")
        }
        return nil
    }
}
