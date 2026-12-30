// SPDX-License-Identifier: MIT
import Foundation
import Security

public protocol SecretStoring: Sendable {
    func read(service: String, account: String) throws -> Data?
    func write(_ data: Data, service: String, account: String) throws
    func delete(service: String, account: String)
    /// Whether the item is there, without reading what it holds.
    func holds(service: String, account: String) throws -> Bool
}

public extension SecretStoring {
    func holds(service: String, account: String) throws -> Bool {
        try read(service: service, account: account) != nil
    }
}

public struct SharedKeychainFailure: Error, Equatable, Sendable {
    public let status: OSStatus

    public init(status: OSStatus) {
        self.status = status
    }
}
