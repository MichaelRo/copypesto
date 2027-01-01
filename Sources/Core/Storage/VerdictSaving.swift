// SPDX-License-Identifier: MIT
import Foundation

public struct VerdictSaving: Sendable {
    /// How long to wait before each new try to save a verdict the store refused.
    public var retryDelays: [Duration] = [.seconds(1), .seconds(5), .seconds(30)]
    public var beforeSave: (@Sendable () throws -> Void)?
    /// Every try was refused: some clips stay covered until they are judged again.
    var isOwed = false
}
