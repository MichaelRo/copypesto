// SPDX-License-Identifier: MIT
import Foundation
import UIKit

/// The hosted app's window scene, for a test that draws in a real window. The test process can start before iOS has
/// connected the app's scene (on a loaded machine, or when a suite that needs it runs first), so a test waits for it
/// to appear, up to a deadline, rather than reading `connectedScenes` once and failing or skipping.
@MainActor
enum HostedScene {
    struct Missing: Error, CustomStringConvertible {
        let what: String
        let timeout: Duration

        var description: String {
            "the hosted app had no \(what) after \(timeout)"
        }
    }

    static let timeout = Duration.seconds(10)

    static func scene() async throws -> UIWindowScene {
        try await wait(for: "window scene") {
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        }
    }

    /// The app's own windows, which its scene makes a moment after it connects.
    static func windows() async throws -> [UIWindow] {
        try await wait(for: "window") {
            let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            return windows.isEmpty ? nil : windows
        }
    }

    static func wait<Value>(
        for what: String, timeout: Duration = timeout, poll: Duration = .milliseconds(20),
        value: () -> Value?
    ) async throws
    -> Value {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while true {
            if let found = value() { return found }
            guard clock.now < deadline else { throw Missing(what: what, timeout: timeout) }
            try await Task.sleep(for: poll)
        }
    }
}
