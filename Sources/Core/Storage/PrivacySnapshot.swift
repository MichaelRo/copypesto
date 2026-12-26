// SPDX-License-Identifier: MIT
import Foundation

/// What the privacy dashboard shows about the history: numbers only.
public struct PrivacySnapshot: Sendable, Equatable {
    public let clipCount: Int
    public let pinnedCount: Int
    public let maskedSecretCount: Int
    public let oldest: Date?
    /// What Pesto's folder takes on disk.
    public let bytesOnDisk: Int

    public init(
        clipCount: Int, pinnedCount: Int, maskedSecretCount: Int, oldest: Date?, bytesOnDisk: Int = 0
    ) {
        self.clipCount = clipCount
        self.pinnedCount = pinnedCount
        self.maskedSecretCount = maskedSecretCount
        self.oldest = oldest
        self.bytesOnDisk = bytesOnDisk
    }
}
